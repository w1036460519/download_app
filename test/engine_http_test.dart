import 'dart:async';
import 'dart:convert';

import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/models/task_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const interval = Duration(milliseconds: 600);

http.Response ok(Object data) =>
    http.Response.bytes(utf8.encode(jsonEncode({'code': 0, 'msg': '', 'data': data})), 200);

/// 按请求顺序返回响应，可用 Completer 暂停任意一步，全程不监听端口。
class PollFixture {
  final List<http.Request> requests = [];
  final List<List<String>> snapshots = [];
  final List<String> updates = [];
  final List<String> warnings = [];
  final List<FutureOr<http.Response>> replies;

  late final engine = EngineHttp(
    Uri.parse('https://example.invalid/api/'),
    MockClient((request) async {
      requests.add(request);
      return replies.removeAt(0);
    }),
    token: 'test-token',
    onWarning: warnings.add,
  );
  late final poller = TaskPoller<String>(
    () => engine.read('v1/tasks', null, (data) => List<String>.from(data as List)),
    (s) => s,
    (s) => 'deleted-$s',
    updates.add,
    snapshots.add,
    warnings.add,
  );

  PollFixture(this.replies);

  List<String> get trace =>
      requests.map((r) => '${r.method} ${r.url.toString().replaceFirst(r.url.origin, '')}').toList();
}

void main() {
  test('本机轮询区分稀疏降级和真实存储故障，忽略敏感字段与格式错误', () async {
    final warnings = <String>[];
    final errors = <String>[];
    final data = jsonEncode({
      'code': 0,
      'msg': '',
      'data': 42,
      'storage_events': [
        null,
        {'op': 'set_sparse', 'kind': 'Unsupported', 'code': 50, 'fallback': true},
        {
          'op': 'write',
          'kind': 'StorageFull',
          'code': 28,
          'task': 3,
          'file': 'deadbeef12345678',
          'offset': 8192,
          'bytes': 256,
          'path': '/private/secret',
        },
        {'op': 'open_read', 'kind': 'PermissionDenied', 'code': 13, 'file': '/private/secret'},
        {'op': 'sqlite', 'kind': 'DiskFull', 'code': 13, 'task': 'secret'},
        {'op': 'https://secret', 'kind': 'Unsupported'},
      ],
    });
    final engine = EngineHttp(
      Uri.parse('http://127.0.0.1:1234/'),
      MockClient((_) async => http.Response(data, 200)),
      token: 'test-token',
      onWarning: warnings.add,
      onStorageError: errors.add,
    );
    addTearDown(engine.close);
    expect(await engine.read('v1/tasks', null, (v) => v), 42);
    expect(warnings.single, contains('已回退到普通写入'));
    expect(errors, hasLength(3));
    expect(
      errors.first,
      contains('磁盘空间不足 op=write kind=StorageFull osCode=28 file=deadbeef12345678 task=3 offset=8192 bytes=256'),
    );
    expect(errors[1], contains('访问权限不足'));
    expect(errors.last, contains('sqliteCode=13'));
    expect([...warnings, ...errors].join(), isNot(contains('secret')));
  });

  test('存储日志写入失败不改写业务结果，远程响应不进入本地存储日志', () async {
    var logged = 0;
    for (final host in ['127.0.0.1', 'example.invalid']) {
      final engine = EngineHttp(
        Uri.http(host, '/'),
        MockClient(
          (_) async => http.Response(
            jsonEncode({
              'code': 5,
              'msg': 'failed',
              'data': null,
              'storage_events': [
                {'op': 'create', 'kind': 'PermissionDenied'},
              ],
            }),
            200,
          ),
        ),
        token: 'test-token',
        onStorageError: (_) {
          logged++;
          throw StateError('log failed');
        },
      );
      addTearDown(engine.close);
      expect((await engine.call<void>('v1/tasks/add', {}, (_) {})).code, 5);
    }
    expect(logged, 1);
  });

  testWidgets('读取快照，断线保留列表，重连后按任务号通知删除', (tester) async {
    final f = PollFixture([
      ok(['a', 'b']),
      http.Response('offline', 503),
      ok(['b', 'c']),
    ]);
    await f.poller.start();
    expect(f.snapshots, [
      ['a', 'b'],
    ]);
    expect(f.requests.single.headers['Authorization'], 'Bearer test-token');
    await tester.pump(interval);
    expect(f.updates, isEmpty);
    await tester.pump(interval);
    expect(f.updates, ['deleted-a', 'b', 'c']);
    expect(f.trace, List.filled(3, 'GET /api/v1/tasks'));
    f.poller.stop();
  });

  testWidgets('不重叠轮询，支持在初始或后续读取时停止并丢弃迟到的响应', (tester) async {
    for (final initial in [true, false]) {
      final late = Completer<http.Response>();
      final f = PollFixture([
        if (!initial) ok(['a']),
        late.future,
      ]);
      final startup = f.poller.start();
      await tester.pump();
      if (!initial) await tester.pump(interval);
      await tester.pump(const Duration(seconds: 5));
      expect(f.requests, hasLength(initial ? 1 : 2));
      f.poller.stop();
      late.complete(ok(['b']));
      await tester.pump();
      await startup;
      await tester.pump(const Duration(seconds: 5));
      expect(f.snapshots, hasLength(initial ? 0 : 1));
      expect(f.updates, isEmpty);
      expect(f.requests, hasLength(initial ? 1 : 2));
    }
  });

  test('命令通过原操作号等待最终结果，排空期间只查询回执', () async {
    const id = [12, 34];
    final f = PollFixture([
      for (final phase in [
        'Accepted',
        'Draining',
        {
          'Finished': {'Ok': 'Applied'},
        },
      ])
        ok({'operation_id': id, 'phase': phase}),
    ]);
    final result = await f.engine.command({
      'Remove': [1, 2],
    });
    expect(result.isSuccess, isTrue);
    expect(f.trace, ['POST /api/v1/commands', 'POST /api/v1/operations', 'POST /api/v1/operations']);
    expect(jsonDecode(f.requests.last.body), {'operation_id': id});
    expect(jsonDecode(f.requests.first.body), {
      'command': {
        'Remove': [1, 2],
      },
    });
  });

  test('回执失败、超时、编号不一致或未确认时不重发写入', () async {
    for (final phase in [
      'Unconfirmed',
      'Accepted',
      {
        'Finished': {'Err': 'Storage'},
      },
    ]) {
      final f = PollFixture([
        ok({
          'operation_id': [4, 5],
          'phase': phase,
        }),
      ]);
      expect(
        (await f.engine.command({
          'Remove': [1, 2],
        }, timeout: Duration.zero)).isSuccess,
        isFalse,
      );
      expect(f.requests, hasLength(1));
    }
    final f = PollFixture([
      ok({
        'operation_id': [4, 5],
        'phase': 'Draining',
      }),
      ok({
        'operation_id': [4, 6],
        'phase': {
          'Finished': {'Ok': 'Applied'},
        },
      }),
    ]);
    expect(
      (await f.engine.command({
        'Remove': [1, 2],
      })).isSuccess,
      isFalse,
    );
    expect(f.requests, hasLength(2));
  });

  test('同一接口连续失败只记录一次，恢复后再次失败重新记录', () async {
    final f = PollFixture([
      http.Response('offline', 503),
      http.Response('offline', 503),
      ok({}),
      http.Response('offline', 503),
    ]);
    await expectLater(f.engine.read('v1/session', null, (v) => v), throwsStateError);
    await expectLater(f.engine.read('v1/session', null, (v) => v), throwsStateError);
    expect(f.warnings, ['[引擎 HTTP] 会话状态失败，HTTP 503']);
    await f.engine.read('v1/session', null, (v) => v);
    await expectLater(f.engine.read('v1/session', null, (v) => v), throwsStateError);
    expect(f.warnings, hasLength(2));
    expect(f.warnings.last, f.warnings.first);
  });

  test('日志只记录操作和业务码，服务端原文仍交给调用方', () async {
    const message = '拒绝删除 /private/secret.txt';
    const url = 'https://example.invalid/file?signature=secret';
    final f = PollFixture([
      http.Response.bytes(utf8.encode(jsonEncode({'code': 5, 'msg': message, 'data': null})), 200),
    ]);
    final result = await f.engine.call<void>('v1/commands?secret=value', {'task_id': url}, (_) {});
    expect(result.message, message);
    expect(f.warnings, ['[引擎 HTTP] 提交命令失败，业务码=5']);
    const key = TaskKey(clientId: 'device-secret', keyType: kKeyTypeHttp, naturalKey: url);
    // Rust 的接口日志测试也用这个输入，确保两端可以按同一个短标识检索。
    expect(key.toString(), 'TaskKey(type=0, ref=11acc3e609a1449d)');
  });

  test('删除失败原样返回业务错误，认证失败不重发写请求', () async {
    final f = PollFixture([
      http.Response.bytes(utf8.encode(jsonEncode({'code': 5, 'msg': '文件正在使用', 'data': null})), 200),
      http.Response('unauthorized', 401),
    ]);
    final result = await f.engine.call<void>('v1/commands', {'task_id': '甲'}, (_) {});
    expect(result.code, 5);
    expect(result.message, '文件正在使用');
    expect(jsonDecode(f.requests.single.body), {'task_id': '甲'});
    expect((await f.engine.call<void>('v1/commands', {'task_id': '甲'}, (_) {})).code, 4);
    expect(f.trace, ['POST /api/v1/commands', 'POST /api/v1/commands']);
  });
}
