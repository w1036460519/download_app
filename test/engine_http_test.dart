import 'dart:async';
import 'dart:convert';

import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/models/task_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'gateway_fixture.dart';

http.Response ok(Object data) =>
    http.Response.bytes(utf8.encode(jsonEncode({'code': 0, 'msg': '', 'data': data})), 200);

/// 按请求顺序返回响应，可用 Completer 暂停任意一步，全程不监听端口。
class HttpFixture {
  final List<http.Request> requests = [];
  final List<String> warnings = [];
  final List<FutureOr<http.Response>> replies;

  late final engine = EngineHttp(
    Uri.parse('https://example.invalid/'),
    protobufClient((request) async {
      requests.add(request);
      return replies.removeAt(0);
    }),
    clientId: 'test',
    resolvePort: () => 0,
    onWarning: warnings.add,
  );
  HttpFixture(this.replies);

  List<String> get trace =>
      requests.map((r) => '${r.method} ${r.url.toString().replaceFirst(r.url.origin, '')}').toList();
}

void main() {
  test('HTTP 和 BT 日志区分协议，保留断点和查询统计，不写入链接、哈希或地址', () async {
    final infos = <String>[];
    final warnings = <String>[];
    for (final host in ['127.0.0.1', 'example.invalid']) {
      final engine = EngineHttp(
        Uri.http(host, '/'),
        protobufClient(
          (_) async => http.Response(
            jsonEncode({
              'code': 0,
              'msg': '',
              'data': 42,
              'http_events': [
                {'op': 'ranges', 'task': 7, 'detail': 'pieces=3 resumed_bytes=64 url=https://secret'},
                {'op': 'http_retry', 'task': 7, 'detail': 'status=429 retry_ms=4000 server_ms=4000', 'warn': true},
              ],
              'bt_events': [
                {
                  'op': 'tracker',
                  'task': 8,
                  'detail': 'tracker=1 swarm=V1 event=Started state=Empty peers=0 hash=secret',
                },
                {
                  'op': 'peer_connected',
                  'task': 8,
                  'detail': 'incoming=false mode=Rc4 utp=true metadata=false swarm=V1 peer=secret',
                },
                {'op': 'peer_verified', 'task': 8, 'detail': 'piece=12 address=secret'},
                {'op': 'piece_timeout', 'task': 8, 'detail': 'piece=12 inflight=2 source=127.0.0.1', 'warn': true},
              ],
            }),
            200,
          ),
        ),
        clientId: 'test',
        resolvePort: () => 0,
        onInfo: infos.add,
        onWarning: warnings.add,
      );
      addTearDown(engine.close);
      expect(await engine.read('session', null, (v) => v), 42);
    }
    expect(infos, hasLength(4));
    expect(warnings, hasLength(2));
    expect(infos.first, contains('[HTTP]'));
    expect(infos.first, contains('pieces=3 resumed_bytes=64'));
    expect(infos.last, contains('[BT]'));
    expect(infos[1], contains('tracker=1 swarm=V1 event=Started state=Empty peers=0'));
    expect(infos[2], contains('incoming=false mode=Rc4 utp=true metadata=false swarm=V1'));
    expect(infos.last, contains('op=peer_verified'));
    expect(warnings.first, contains('status=429 retry_ms=4000'));
    expect(warnings.last, contains('piece=12 inflight=2'));
    expect([...infos, ...warnings].join(), isNot(contains('secret')));
    expect(warnings.last, isNot(contains('127.0.0.1')));
  });

  test('ED2K 仅记录本机事件，过滤地址和链接，写日志失败不影响业务', () async {
    final infos = <String>[];
    final warnings = <String>[];
    for (final host in ['127.0.0.1', 'example.invalid']) {
      final engine = EngineHttp(
        Uri.http(host, '/'),
        protobufClient(
          (_) async => http.Response(
            jsonEncode({
              'code': 0,
              'msg': '',
              'data': 42,
              'ed2k_events': [
                null,
                {'op': 'sources', 'task': 3, 'detail': 'received=0 candidates=0 address=10.1.2.3 secret=token'},
                {'op': 'query_timeout', 'task': 3, 'detail': 'timeout_s=30 reason=ed2k://secret', 'warn': true},
                {'op': 'secret', 'detail': 'secret'},
              ],
            }),
            200,
          ),
        ),
        clientId: 'test',
        resolvePort: () => 0,
        onInfo: infos.add,
        onWarning: (line) {
          warnings.add(line);
          throw StateError('log');
        },
      );
      addTearDown(engine.close);
      expect(await engine.read('session', null, (v) => v), 42);
    }
    expect(infos.single, contains('task=3 received=0 candidates=0'));
    expect(warnings.single, contains('task=3 timeout_s=30'));
    expect([...infos, ...warnings].join(), isNot(contains('secret')));
    expect(infos.single, isNot(contains('10.1.2.3')));
  });

  test('超过回环请求上限时不发包，服务明确拒绝时也不按回执丢失处理', () async {
    final fixture = HttpFixture([http.Response('', 413)]);
    addTearDown(fixture.engine.close);
    final oversized = await fixture.engine.call<void>('tasks/add', {'source': '测' * 1400000}, (_) {});
    expect(oversized.code, 3);
    expect(fixture.requests, isEmpty);
    final rejected = await fixture.engine.call<void>('tasks/inspect', {}, (_) {});
    expect(rejected.code, 3);
    expect(fixture.requests, hasLength(1));
  });

  test('本机响应区分稀疏降级和真实存储故障，忽略敏感字段与格式错误', () async {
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
      protobufClient((_) async => http.Response(data, 200)),
      clientId: 'test',
      resolvePort: () => 0,
      onWarning: warnings.add,
      onStorageError: errors.add,
    );
    addTearDown(engine.close);
    expect(await engine.read('tasks/list', {}, (v) => v), 42);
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
        protobufClient(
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
        clientId: 'test',
        resolvePort: () => 0,
        onStorageError: (_) {
          logged++;
          throw StateError('log failed');
        },
      );
      addTearDown(engine.close);
      expect((await engine.call<void>('tasks/add', {}, (_) {})).code, 5);
    }
    expect(logged, 1);
  });

  test('命令以一次 POST 获取最终结果，使用 Protobuf 且禁止跳转', () async {
    final f = HttpFixture([
      ok({
        'operation_id': [12, 34],
        'phase': {
          'Finished': {'Ok': 'Applied'},
        },
      }),
    ]);
    addTearDown(f.engine.close);
    final result = await f.engine.command({
      'Remove': [1, 2],
    });
    expect(result.isSuccess, isTrue);
    expect(f.trace, ['POST /api/test/commands']);
    expect(f.requests.single.headers['Content-Type'], 'application/x-protobuf');
    expect(f.requests.single.headers.containsKey('Authorization'), isFalse);
    expect(f.requests.single.followRedirects, isFalse);
    expect(requestParams(f.requests.single), {
      'command': {
        'Remove': [1, 2],
      },
    });
  });

  test('失败、缺失操作编号或未完成的回执均不触发重发和查询', () async {
    for (final response in [
      for (final phase in [
        'Unconfirmed',
        'Accepted',
        'Draining',
        {
          'Finished': {'Err': 'Storage'},
        },
      ])
        ok({
          'operation_id': [4, 5],
          'phase': phase,
        }),
      ok({
        'phase': {
          'Finished': {'Ok': 'Applied'},
        },
      }),
      http.Response(jsonEncode({'code': 5, 'msg': 'failed', 'data': null}), 200),
      http.Response('', 503),
    ]) {
      final f = HttpFixture([response]);
      addTearDown(f.engine.close);
      expect(
        (await f.engine.command({
          'Remove': [1, 2],
        })).isSuccess,
        isFalse,
      );
      expect(f.trace, ['POST /api/test/commands']);
    }
  });

  test('同一接口连续失败只记录一次，恢复后再次失败重新记录', () async {
    final f = HttpFixture([
      http.Response('offline', 503),
      http.Response('offline', 503),
      ok({}),
      http.Response('offline', 503),
    ]);
    await expectLater(f.engine.read('session', null, (v) => v), throwsStateError);
    await expectLater(f.engine.read('session', null, (v) => v), throwsStateError);
    expect(f.warnings, ['[引擎 HTTP] 会话状态失败，HTTP 503']);
    await f.engine.read('session', null, (v) => v);
    await expectLater(f.engine.read('session', null, (v) => v), throwsStateError);
    expect(f.warnings, hasLength(2));
    expect(f.warnings.last, f.warnings.first);
  });

  test('日志只记录操作和业务码，服务端原文仍交给调用方', () async {
    const message = '拒绝删除 /private/secret.txt';
    const url = 'https://example.invalid/file?signature=secret';
    final f = HttpFixture([
      http.Response.bytes(utf8.encode(jsonEncode({'code': 5, 'msg': message, 'data': null})), 200),
    ]);
    final result = await f.engine.call<void>('commands?secret=value', {'task_id': url}, (_) {});
    expect(result.message, message);
    expect(f.warnings, ['[引擎 HTTP] 提交命令失败，业务码=5']);
    const key = TaskKey(clientId: 'device-secret', keyType: kKeyTypeHttp, naturalKey: url);
    // Rust 的接口日志测试也用这个输入，确保两端可以按同一个短标识检索。
    expect(key.toString(), 'TaskKey(type=0, ref=11acc3e609a1449d)');
  });

  test('删除失败原样返回业务错误，认证失败不重发写请求', () async {
    final f = HttpFixture([
      http.Response.bytes(utf8.encode(jsonEncode({'code': 5, 'msg': '文件正在使用', 'data': null})), 200),
      http.Response('unauthorized', 401),
    ]);
    final result = await f.engine.call<void>('commands', {'task_id': '甲'}, (_) {});
    expect(result.code, 5);
    expect(result.message, '文件正在使用');
    expect(requestParams(f.requests.single), {'task_id': '甲'});
    expect((await f.engine.call<void>('commands', {'task_id': '甲'}, (_) {})).code, 4);
    expect(f.trace, ['POST /api/test/commands', 'POST /api/test/commands']);
  });
}
