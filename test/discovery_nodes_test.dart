import 'dart:convert';

import 'package:download_app/engine/discovery_nodes.dart';
import 'package:download_app/engine/engine_config.dart';
import 'package:download_app/local_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('旧节点配置默认不监听，两个协议可独立选择，非法值不能开启监听', () {
    final empty = DiscoveryNodes.parse({});
    expect(DiscoveryNodes.decode(jsonEncode(empty)).hasInbound, isFalse);
    for (final bt in [false, true]) {
      for (final ed in [false, true]) {
        final nodes = DiscoveryNodes.decode(jsonEncode(empty.withInbound(bt: bt, ed2k: ed)));
        expect(nodes.btInbound, bt);
        expect(nodes.ed2kInbound, ed);
      }
    }
    expect(() => DiscoveryNodes.decode(jsonEncode({...empty.toJson(), 'bt_inbound': 'true'})), throwsFormatException);
  });

  test('四类地址独立去重、保留顺序并映射到 Rust 字段', () {
    final nodes = DiscoveryNodes.parse({
      DiscoveryKind.servers: ' 1.1.1.1:4661,\r\n 8.8.8.8:65535,1.1.1.1:4661',
      DiscoveryKind.dht: '1.1.1.1:4661',
      DiscoveryKind.kad: '1.1.1.1:1',
    });
    expect(nodes.count, 4);
    expect(DiscoveryNodes.decode(jsonEncode(nodes)).toJson(), {
      'ed2k_servers': ['1.1.1.1:4661', '8.8.8.8:65535'],
      'kad_bootstrap': ['1.1.1.1:1'],
      'bt_bootstrap': ['1.1.1.1:4661'],
      'ed2k_peers': <String>[],
    });
    expect(() => nodes[DiscoveryKind.servers].clear(), throwsUnsupportedError);
  });

  test('不接受非公网地址、无效端口或超出 Rust 上限的列表', () {
    DiscoveryNodes parse(String input) => DiscoveryNodes.parse({DiscoveryKind.kad: input});
    for (final ip in [
      '0.1.2.3',
      '10.0.0.1',
      '100.64.0.1',
      '100.127.0.1',
      '127.0.0.1',
      '169.254.0.1',
      '172.31.0.1',
      '192.0.0.1',
      '192.0.2.1',
      '192.88.99.1',
      '192.168.0.1',
      '198.19.0.1',
      '198.51.100.1',
      '203.0.113.1',
      '224.0.0.1',
      '255.255.255.255',
      '[::1]',
      '01.2.3.4',
      '1.1.1.256',
      '1.1.1',
      'host',
    ]) {
      expect(() => parse('$ip:4661'), throwsFormatException, reason: ip);
    }
    for (final port in ['0', '-1', '65536', '01', '0x01', '1:2', '']) {
      expect(() => parse('1.1.1.1:$port'), throwsFormatException, reason: port);
    }
    final full = List.generate(64, (i) => '1.1.1.1:${i + 1}').join('\n');
    expect(parse('$full,1.1.1.1:1').count, 64);
    expect(() => parse('$full,1.1.1.1:65'), throwsFormatException);
  });

  test('回环联调仅接收非特权回环端口，联调配置不能作为公网节点恢复', () {
    DiscoveryNodes parse(String address) => DiscoveryNodes.parse({DiscoveryKind.peers: address}, loopbackOnly: true);
    expect(() => parse('127.0.0.1:1023'), throwsFormatException);
    expect(() => parse('1.1.1.1:1024'), throwsFormatException);
    final local = parse('127.0.0.1:1024');
    expect(() => DiscoveryNodes.decode(jsonEncode(local)), throwsFormatException);
  });

  test('保存后标记等待重启，撤销、清空、重载和损坏配置可恢复', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await LocalStore.instance;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => '/test');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final engine = EngineConfig.instance;
    await engine.initialize();
    final original = engine.nodes;
    final changed = DiscoveryNodes.parse({DiscoveryKind.servers: '1.1.1.1:4661'});
    const ed = ['ed2k://|file|sample.bin|26|D79E1C308AA5BBCDEEA8ED63DF412DA9|/'];
    const magnet = 'magnet:?xt=urn:btih:0123456789012345678901234567890123456789';
    expect(engine.sourceHint(ed), contains('暂无来源'));
    expect(engine.sourceHint([magnet]), contains('Tracker'));
    expect(engine.sourceHint(['$magnet&tr=udp%3A%2F%2Ftracker.test%3A80']), isNull);
    await engine.saveNodes(DiscoveryNodes.parse({DiscoveryKind.dht: '1.1.1.1:6881'}));
    expect(engine.sourceHint([magnet]), contains('重启'));
    expect(engine.sourceHint(ed), contains('暂无来源'));
    await engine.saveNodes(changed);
    expect(engine.sourceHint(ed), contains('重启'));
    expect(engine.nodesPending, isTrue);
    expect(DiscoveryNodes.decode(store.getDiscoveryNodes()!).toJson(), changed.toJson());
    await engine.saveNodes(original);
    expect(engine.nodesPending, isFalse);
    await engine.saveNodes(changed);
    await engine.initialize();
    expect(engine.nodesPending, isFalse);
    expect(engine.nodes.toJson(), changed.toJson());
    expect(engine.sourceHint(ed), isNull);
    await store.setDiscoveryNodes('{"ed2k_servers":[1]}');
    await engine.initialize();
    expect(engine.invalidNodes, isTrue);
    expect(engine.nodes.count, 0);
    await engine.saveNodes(DiscoveryNodes.parse({}));
    await engine.initialize();
    expect(engine.invalidNodes, isFalse);
    expect(engine.nodes.count, 0);
  });
}
