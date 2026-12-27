import 'dart:async';

import 'package:download_app/engine/generated/engine.pb.dart' as pb;

import 'gateway_fixture.dart';

import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/kernel_tasks.dart';
import 'package:download_app/engine/models/task_snapshot.dart';
import 'package:download_app/engine/models/bt_traffic.dart';
import 'package:download_app/engine/task_subscription.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// 仅模拟本机管理接口的消息分段、并发更新和断线，不涉及下载协议或对端。
class _Fixture {
  final requests = <http.BaseRequest>[];
  final feeds = <StreamController<List<int>>>[];
  final resets = <bool>[];
  final updates = <TaskSnapshot>[];
  final snapshots = <List<TaskSnapshot>>[];
  final warnings = <String>[];
  final details = <String>[];
  final row = <String, dynamic>{
    'task_id': [1, 1],
    'display': {'name': 'sample', 'path': '', 'directory': false, 'created': 1, 'link': 'https://example.invalid/a'},
    'state': 'Running',
    'view': <String, dynamic>{
      'task': {'protocol': 'Http', 'download': 'Active', 'size': 4, 'written': 0, 'uploaded': 0},
    },
  };
  int cursor = 0;
  BtTraffic? traffic;
  int socketBytes = 0;
  int aborts = 0;
  bool removed = false, changed = false, fail = false;
  Completer<void>? pending;
  late final httpClient = EngineHttp(
    Uri.parse('http://127.0.0.1:1234/'),
    MockClient.streaming((request, body) async {
      requests.add(request);
      final input = readParams(await body.toBytes());
      http.StreamedResponse ok(Object? data) =>
          http.StreamedResponse(Stream.value(replyBytes({'code': 0, 'msg': '', 'data': data})), 200);
      switch (request.url.path) {
        case '/api/test/tasks/changes':
          final response = ok({
            'cursor': 'c${++cursor}',
            'bt_traffic': {
              for (final channel in ['tracker_http', 'tracker_udp', 'peer_tcp', 'peer_utp', 'dht', 'total', 'body'])
                channel: {
                  'received': ['tracker_udp', 'total'].contains(channel) ? socketBytes : 0,
                  'sent': 0,
                },
            },
            'reset': !input.containsKey('cursor'),
            'task_ids': [
              if (changed) [1, 1],
            ],
          });
          await pending?.future;
          return response;
        case '/api/test/tasks/list':
          return ok([if (!removed) row]);
        case '/api/test/tasks/inspect':
          if (fail) return http.StreamedResponse(const Stream.empty(), 503);
          return ok(removed ? null : row);
        default:
          throw StateError('unexpected request');
      }
    }),
    clientId: 'test',
    frames: (uri, abort) {
      requests.add(http.Request('GET', uri)..followRedirects = false);
      final feed = StreamController<List<int>>();
      feeds.add(feed);
      unawaited(
        abort.then((_) {
          aborts++;
          if (!feed.isClosed) unawaited(feed.close());
        }),
      );
      return feed.stream;
    },
    onWarning: warnings.add,
  );
  late final tasks = KernelTasks(httpClient, 'test', onTraffic: (v) => traffic = v);
  late final TaskSubscription subscription = TaskSubscription(
    http: httpClient,
    synchronize: (reset) {
      resets.add(reset);
      return tasks.synchronize(reconnect: reset);
    },
    onChange: (item) {
      updates.add(item);
      final current = subscription.currentDetail(item.key);
      if (current != null) details.add(current.data!.snapshot.name);
    },
    onReload: snapshots.add,
  );
  void push(pb.Event_Kind kind) => feeds.last.add(pb.Event(clientId: "test", kind: kind).writeToBuffer());
  void notify() => push(pb.Event_Kind.CHANGED);
  List<String> get trace => requests.map((r) => r.url.pathSegments.last).toList();
  Future<void> start(WidgetTester tester) async {
    final started = subscription.start();
    await tester.pump();
    push(pb.Event_Kind.READY);
    await tester.pump();
    expect(snapshots, isNotEmpty);
    await started;
  }

  void dispose() {
    subscription.stop();
    httpClient.close();
  }
}

void main() {
  testWidgets('恢复前台只替换一次通知通道，旧请求不能覆盖新快照', (tester) async {
    final f = _Fixture();
    await f.start(tester);
    f.pending = Completer<void>();
    f.notify();
    await tester.pump();
    f.subscription.resume();
    f.subscription.resume();
    await tester.pump();
    expect(f.aborts, 1);
    expect(f.feeds, hasLength(2));
    f.push(pb.Event_Kind.READY);
    await tester.pump();
    f.pending!.complete();
    await tester.pump();
    expect(f.resets, [false, false, true]);
    expect(f.snapshots, hasLength(2));
    expect(f.updates, isEmpty);
    f.dispose();
  });

  testWidgets('恢复前台跳过断线等待，旧定时器不能再建立连接', (tester) async {
    final f = _Fixture();
    await f.start(tester);
    await f.feeds.single.close();
    await tester.pump();
    f.subscription.resume();
    await tester.pump();
    f.push(pb.Event_Kind.READY);
    await tester.pump(const Duration(seconds: 2));
    expect(f.resets, [false, true]);
    expect(f.feeds, hasLength(2));
    f.dispose();
  });

  testWidgets('纯通道流量通知只读取增量，不刷新任务或详情', (tester) async {
    final f = _Fixture();
    await f.start(tester);
    expect(f.traffic!.total.received, 0);
    f.socketBytes = 123;
    f.notify();
    await tester.pump();
    expect(f.trace, ['ws', 'changes', 'list', 'changes']);
    expect(f.traffic!.trackerUdp.received, 123);
    expect(f.traffic!.total.received, 123);
    expect(f.traffic!.body.received, 0);
    expect(f.updates, isEmpty);
    expect(f.snapshots, hasLength(1));
    f.dispose();
  });

  testWidgets('手动读取提前推进游标时下一次通知仍能更新界面', (tester) async {
    final f = _Fixture();
    await f.start(tester);
    f.changed = true;
    f.row['display']['name'] = 'manual';
    expect((await f.tasks.list()).single.name, 'manual');
    f.changed = false;
    f.notify();
    await tester.pump();
    expect(f.updates.single.name, 'manual');
    expect(f.trace.where((p) => p == 'inspect'), hasLength(1));
    f.dispose();
  });

  testWidgets('速率由内核归零，不启动本地计时器或轮询，速率事件复用本次详情', (tester) async {
    final f = _Fixture();
    await f.start(tester);
    f.changed = true;
    f.row['view']['task']['written'] = 4;
    f.row['view']['priority'] = 2;
    f.row['view']['download_rate'] = 100;
    f.notify();
    await tester.pump();
    expect(f.updates.single.downloadRate, 100);
    expect(f.updates.last.priority, 2);
    final requests = f.trace;
    await tester.pump(const Duration(minutes: 3));
    expect(f.trace, requests);
    f.changed = false;
    expect((await f.tasks.list()).single.downloadRate, 100);
    f.changed = true;
    f.row['view']['download_rate'] = 0;
    f.notify();
    await tester.pump();
    expect(f.updates.map((snapshot) => snapshot.downloadRate), [100, 0]);
    expect(f.details, ['sample', 'sample']);
    expect(f.trace.where((p) => p == 'inspect'), hasLength(2));
    f.changed = false;
    expect((await f.tasks.list()).single.downloadRate, 0);
    f.dispose();
  });

  testWidgets('同一会话只建立一条订阅，空闲或心跳不会读取任务', (tester) async {
    final f = _Fixture();
    await f.start(tester);
    await f.subscription.start();
    expect(f.trace, ['ws', 'changes', 'list']);
    final request = f.requests.first;
    expect(request.method, 'GET');
    expect(request.url.toString(), 'ws://127.0.0.1:1234/api/test/ws');
    expect(request.followRedirects, isFalse);
    f.push(pb.Event_Kind.UNKNOWN);
    await tester.pump(const Duration(minutes: 5));
    expect(f.trace, ['ws', 'changes', 'list']);
    expect(f.snapshots.single.single.name, 'sample');
    f.changed = true;
    f.row['display']['name'] = 'new';
    f.notify();
    await tester.pump();
    expect(f.updates.single.name, 'new');
    expect(f.details, ['new']);
    expect(f.trace, ['ws', 'changes', 'list', 'changes', 'inspect']);
    f.removed = true;
    f.notify();
    await tester.pump();
    expect(f.updates.last.isDelete, isTrue);
    f.dispose();
    await tester.pump(const Duration(minutes: 1));
    expect(f.aborts, 1);
    expect(f.feeds, hasLength(1));
  });

  testWidgets('通知合并且串行处理，首次补快照时到达的事件不会遗漏', (tester) async {
    final f = _Fixture();
    final held = f.pending = Completer<void>();
    final started = f.subscription.start();
    await tester.pump();
    f.push(pb.Event_Kind.READY);
    await tester.pump();
    f.changed = true;
    for (var i = 0; i < 10; i++) {
      f.notify();
    }
    await tester.pump();
    expect(f.trace, ['ws', 'changes']);
    f.pending = null;
    held.complete();
    await tester.pump();
    await started;
    expect(f.trace, ['ws', 'changes', 'list', 'changes', 'inspect']);
    expect(f.resets, [false, false]);
    f.dispose();
    await tester.pump();
  });

  for (final fail in [false, true]) {
    testWidgets('${fail ? "读取失败" : "连接关闭"}后保留旧列表，退避重连补齐完整快照', (tester) async {
      final f = _Fixture();
      await f.start(tester);
      if (fail) {
        f.changed = f.fail = true;
        f.notify();
      } else {
        unawaited(f.feeds.single.close());
      }
      await tester.pump();
      expect(f.snapshots.single, hasLength(1));
      expect(f.updates, isEmpty);
      await tester.pump(const Duration(milliseconds: 999));
      expect(f.feeds, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(f.feeds, hasLength(2));
      f.changed = f.fail = false;
      f.removed = true;
      f.push(pb.Event_Kind.READY);
      await tester.pump();
      expect(f.resets.last, isTrue);
      expect(f.snapshots.last, isEmpty);
      expect(f.trace.sublist(f.trace.length - 3), ['ws', 'changes', 'list']);
      f.dispose();
      await tester.pump();
      expect(f.aborts, 2);
    });
  }

  testWidgets('停止时撤销连接和重连计划，丢弃迟到的快照', (tester) async {
    final f = _Fixture();
    f.pending = Completer<void>();
    final started = f.subscription.start();
    await tester.pump();
    f.push(pb.Event_Kind.READY);
    await tester.pump();
    f.subscription.stop();
    f.pending!.complete();
    await tester.pump();
    await started;
    await tester.pump(const Duration(minutes: 1));
    expect(f.snapshots, isEmpty);
    expect(f.aborts, 1);
    expect(f.feeds, hasLength(1));
    f.dispose();
  });
}
