import 'dart:async';
import 'dart:convert';

import 'package:download_app/engine/discovery_nodes.dart';
import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/network_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'gateway_fixture.dart';

http.Response ok([Object? data]) => http.Response(jsonEncode({'code': 0, 'msg': '', 'data': data}), 200);

http.Response session({bool disabled = false, bool online = true, String? reason, int occupied = 0, int epoch = 1}) =>
    ok({
      'network_disabled': disabled,
      'online': online,
      'offline_reason': reason,
      'network': {'occupied': occupied, 'epoch': epoch},
      'inbound': {'bt': online ? 'listening' : 'waiting'},
    });

http.Response disabled({int occupied = 0}) =>
    session(disabled: true, online: false, reason: 'user_disabled', occupied: occupied);

class Fixture {
  final sync = NetworkPolicySync();
  final requests = <http.Request>[];
  final replies = <FutureOr<http.Response>>[];
  late final client = fixtureEngine(
    Uri.http('127.0.0.1:8080', '/'),
    protobufClient((request) async {
      requests.add(request);
      return replies.removeAt(0);
    }),
  );

  List<String> get calls => requests.map((request) => request.url.path).toList();
  List<JsonObject> get policies => [
    for (final request in requests)
      if (request.url.path == '/api/test/online') requestParams(request),
  ];
  Future<int> toggle(bool value) => sync.set(networkType: 1, allowMobileData: false, networkDisabled: value);

  Future<void> start() async {
    replies.addAll([ok(), session()]);
    expect(await sync.attach(client), 0);
    expect(sync.state.value, NetworkPolicyState.confirmed);
    requests.clear();
  }

  void close() {
    sync.detach();
    client.close();
  }
}

void main() {
  testWidgets('禁网请求未到达时读取在线状态，桌面端没有网络变化也持续退避重试', (tester) async {
    final f = Fixture();
    addTearDown(f.close);
    await f.start();
    final response = Completer<http.Response>();
    f.replies.addAll([http.Response('', 503), response.future, ok(), disabled(occupied: 1), ok(), disabled()]);
    final setting = f.toggle(true);
    await tester.pump();
    expect(f.calls, ['/api/test/online', '/api/test/session']);
    expect(f.sync.state.value, NetworkPolicyState.pending);
    response.complete(session());
    expect(await setting, 1);
    expect(f.sync.state.value, NetworkPolicyState.mismatch);
    await tester.pump(const Duration(milliseconds: 999));
    expect(f.policies, hasLength(1));
    await tester.pump(const Duration(milliseconds: 1));
    expect(f.sync.state.value, NetworkPolicyState.mismatch);
    await tester.pump(const Duration(milliseconds: 1999));
    expect(f.policies, hasLength(2));
    await tester.pump(const Duration(milliseconds: 1));
    expect(f.sync.state.value, NetworkPolicyState.confirmed);
    expect(f.sync.inbound.value?.bt, InboundState.waiting);
    await tester.pump(const Duration(minutes: 1));
    expect(f.policies, hasLength(3));
    expect(f.policies, everyElement({'online': false, 'network_disabled': true, 'mobile_restricted': false}));
  });

  testWidgets('设置与回读均超时时保持未确认，重试成功后忽略旧会话的迟到回包', (tester) async {
    final f = Fixture();
    addTearDown(f.close);
    await f.start();
    final write = Completer<http.Response>();
    final read = Completer<http.Response>();
    f.replies.addAll([write.future, read.future, ok(), disabled()]);
    final setting = f.toggle(true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 30));
    expect(f.calls, ['/api/test/online', '/api/test/session']);
    await tester.pump(const Duration(seconds: 5));
    expect(await setting, 1);
    expect(f.sync.state.value, NetworkPolicyState.unknown);
    await tester.pump(const Duration(seconds: 1));
    expect(f.sync.state.value, NetworkPolicyState.confirmed);
    write.complete(http.Response('', 503));
    read.complete(session());
    await tester.pump(const Duration(seconds: 30));
    expect(f.sync.state.value, NetworkPolicyState.confirmed);
    expect(f.sync.inbound.value?.bt, InboundState.waiting);
    expect(f.calls, ['/api/test/online', '/api/test/session', '/api/test/online', '/api/test/session']);
  });

  testWidgets('禁网回执丢失但会话已确认关闭，不会重复下发', (tester) async {
    final f = Fixture();
    addTearDown(f.close);
    await f.start();
    f.replies.addAll([http.Response('', 503), disabled()]);
    expect(await f.toggle(true), 0);
    expect(f.sync.state.value, NetworkPolicyState.confirmed);
    await tester.pump(const Duration(minutes: 1));
    expect(f.calls, ['/api/test/online', '/api/test/session']);
  });

  testWidgets('写入成功后查询断线或字段不完整只重试查询，不能先显示已禁网', (tester) async {
    final f = Fixture();
    addTearDown(f.close);
    await f.start();
    f.replies.addAll([
      ok(),
      http.Response('', 502),
      ok({'network_disabled': true}),
      disabled(),
    ]);
    await f.toggle(true);
    expect(f.sync.state.value, NetworkPolicyState.unknown);
    expect(f.sync.inbound.value, isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(f.sync.state.value, NetworkPolicyState.unknown);
    await tester.pump(const Duration(seconds: 2));
    expect(f.sync.state.value, NetworkPolicyState.confirmed);
    expect(f.calls, ['/api/test/online', '/api/test/session', '/api/test/session', '/api/test/session']);
  });

  testWidgets('禁网尚未确认时重新启用，旧查询结果不能覆盖新意图或安排旧重试', (tester) async {
    final f = Fixture();
    addTearDown(f.close);
    await f.start();
    final response = Completer<http.Response>();
    f.replies.addAll([ok(), response.future, ok(), session()]);
    final first = f.toggle(true);
    await tester.pump();
    final second = f.toggle(false);
    response.complete(disabled());
    await first;
    expect(await second, 0);
    expect(f.sync.state.value, NetworkPolicyState.confirmed);
    expect(f.sync.inbound.value?.bt, InboundState.listening);
    await tester.pump(const Duration(minutes: 1));
    expect(f.policies.map((p) => p['network_disabled']), [true, false]);
  });

  testWidgets('切网回执丢失时核对网络代次，不重复撤销已建立的连接', (tester) async {
    final f = Fixture();
    addTearDown(f.close);
    await f.start();
    f.replies.addAll([http.Response('', 503), http.Response('', 503), session(epoch: 2)]);
    expect(await f.sync.set(networkType: 2, allowMobileData: true), 1);
    expect(f.sync.state.value, NetworkPolicyState.unknown);
    await tester.pump(const Duration(seconds: 1));
    expect(f.sync.state.value, NetworkPolicyState.confirmed);
    expect(f.calls, ['/api/test/network-changed', '/api/test/session', '/api/test/session']);
  });

  testWidgets('停止后取消退避，禁网意图保留给新会话', (tester) async {
    final f = Fixture();
    addTearDown(f.close);
    await f.start();
    f.replies.addAll([http.Response('', 503), http.Response('', 503)]);
    expect(await f.toggle(true), 1);
    expect(f.sync.state.value, NetworkPolicyState.unknown);
    f.sync.detach();
    await tester.pump(const Duration(minutes: 1));
    expect(f.calls, ['/api/test/online', '/api/test/session']);
    expect(f.sync.state.value, NetworkPolicyState.idle);
    f.replies.addAll([ok(), disabled()]);
    expect(await f.sync.attach(f.client), 0);
    expect(f.policies.last['network_disabled'], true);
    expect(f.sync.state.value, NetworkPolicyState.confirmed);
  });

  testWidgets('切换网络后必须核对离线原因，不能把蜂窝限制误认为主动禁网', (tester) async {
    final f = Fixture();
    addTearDown(f.close);
    await f.start();
    f.replies.addAll([
      ok(),
      session(disabled: true, online: false, reason: 'user_disabled'),
      ok(),
      session(online: false, reason: 'mobile_data_restricted'),
      ok(),
      ok(),
      session(),
    ]);
    await f.sync.set(networkType: 2, allowMobileData: false);
    expect(f.sync.state.value, NetworkPolicyState.mismatch);
    await tester.pump(const Duration(seconds: 1));
    expect(f.sync.state.value, NetworkPolicyState.confirmed);
    expect(f.policies.last['mobile_restricted'], true);
    expect(await f.toggle(false), 0);
    expect(f.calls.skip(4), ['/api/test/network-changed', '/api/test/online', '/api/test/session']);
  });
}
