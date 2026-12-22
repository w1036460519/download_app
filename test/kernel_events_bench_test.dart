import 'dart:async';
import 'dart:convert';

import 'dart:io';

import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/engine_native.dart';
import 'package:download_app/engine/kernel_tasks.dart';
import 'package:download_app/engine/models/dw_result.dart';
import 'package:download_app/engine/models/task_snapshot.dart';
import 'package:download_app/engine/task_subscription.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';

/// 只计量任务同步期间的管理请求。保留原生宿主的真实客户端、令牌与超时处理。
class _EventTraffic implements EngineHttp {
  _EventTraffic(this._http);
  final EngineHttp _http;
  final requests = <String, int>{};

  void _count(String path) => requests.update(path, (n) => n + 1, ifAbsent: () => 1);

  @override
  Future<T> read<T>(String path, JsonObject? body, T Function(Object?) decode) {
    _count(path);
    return _http.read(path, body, decode);
  }

  @override
  Future<DwResult<T>> call<T>(String path, JsonObject? body, T Function(Object?) decode) {
    _count(path);
    return _http.call(path, body, decode);
  }

  @override
  Future<DwResult<void>> command(JsonObject command) {
    _count('v1/commands');
    return _http.command(command);
  }

  @override
  Stream<TaskSignal> taskEvents(Future<void> abort) {
    _count('v1/tasks/events');
    return _http.taskEvents(abort);
  }

  @override
  String? get token => _http.token;
  @override
  void Function(String)? get onWarning => _http.onWarning;
  @override
  void Function(String)? get onStorageError => _http.onStorageError;
  @override
  void close() => _http.close();
}

/// 将 DW_LIB_PATH 指向当前原生库，运行
/// flutter test --no-pub --concurrency=1 --reporter expanded --dart-define=RUN_KERNEL_BENCH=true test/kernel_events_bench_test.dart
void main() {
  const enabled = bool.fromEnvironment('RUN_KERNEL_BENCH');
  test(
    '真实 SSE 订阅 1、100、500 项，空闲时零请求，暂停后只获取目标实例',
    () async {
      expect(Platform.environment['DW_LIB_PATH']?.isNotEmpty, isTrue, reason: '请设置 DW_LIB_PATH');
      const client = 'events-bench';
      final root = await Directory.systemTemp.createTemp('kernel-events-bench-');
      addTearDown(() => root.delete(recursive: true));
      final host = EngineHost();
      addTearDown(host.stop);
      Future<_EventTraffic> start() async {
        final service = _EventTraffic(
          await host.start({
            'document_path': root.path,
            'client_id': client,
            'start_offline': true,
            'loopback_only': true,
          }),
        );
        expect(await service.read('v1/session', null, (data) => (data as JsonObject)['online']), isFalse);
        service.requests.clear();
        return service;
      }

      var http = await start();
      addTearDown(() => http.close());
      var tasks = KernelTasks(http, client);
      var created = 0;
      for (final size in [1, 100, 500]) {
        while (created < size) {
          final result = await tasks.addLink('http://127.0.0.1:45550/task-$created.bin', root.path);
          expect(result.isSuccess, isTrue, reason: result.message);
          created++;
        }
        // 实际停止再启动原生服务。只统计宿主初始化，不计原生服务启动和离线状态探测。
        http.close();
        host.stop();
        http = await start();
        tasks = KernelTasks(http, client);
        final restore = Stopwatch()..start();
        final reloaded = <List<TaskSnapshot>>[];
        final updates = StreamController<TaskSnapshot>.broadcast();
        final subscription = TaskSubscription(
          http: http,
          synchronize: (reset) => tasks.synchronize(reconnect: reset),
          onChange: updates.add,
          onReload: reloaded.add,
        );
        try {
          await subscription.start().timeout(const Duration(seconds: 10));
          restore.stop();
          final initial = reloaded.single;
          expect(initial, hasLength(size));
          expect(initial.map((task) => task.status), everyElement(TaskStatus.queued));
          final key = initial.last.key;
          final requests = Map.of(http.requests);
          expect(requests, {'v1/tasks/events': 1, 'v1/tasks/changes': 1, 'v1/tasks/list': 1});
          http.requests.clear();
          // 超过旧客户端的两个刷新周期，确认没有自动查询。
          await Future<void>.delayed(const Duration(milliseconds: 1500));
          expect(http.requests, isEmpty);
          final idleRss = ProcessInfo.currentRss;
          final pauseUs = <int>[];
          for (var i = 0; i < 3; i++) {
            for (final paused in [true, false]) {
              final status = paused ? TaskStatus.paused : TaskStatus.queued;
              final applied = updates.stream.firstWhere((row) => row.key == key && row.status == status);
              final clock = Stopwatch()..start();
              final result = await tasks.control(paused ? 'Pause' : 'Resume', key);
              expect(result.isSuccess, isTrue, reason: result.message);
              await applied.timeout(const Duration(seconds: 5));
              if (paused) pauseUs.add(clock.elapsedMicroseconds);
            }
          }
          expect(http.requests['v1/commands'], 6);
          expect(http.requests['v1/tasks/inspect'], greaterThanOrEqualTo(6));
          expect(http.requests.keys, everyElement(isIn(['v1/commands', 'v1/tasks/changes', 'v1/tasks/inspect'])));
          stdout.writeln(
            jsonEncode({
              'tasks': size,
              'requests_per_init': requests,
              'init_us': restore.elapsedMicroseconds,
              'idle_requests': 0,
              'pause_to_notification_us': pauseUs,
              'process_rss_bytes': idleRss,
              'active_requests': http.requests,
            }),
          );
        } finally {
          subscription.stop();
          await updates.close();
        }
      }
    },
    skip: !enabled,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
