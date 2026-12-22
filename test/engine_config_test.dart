import 'package:download_app/engine/engine_config.dart';
import 'package:download_app/local_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Tracker 拒绝无效端口、凭据、片段、保留查询参数和越界地址', () async {
    expect(isValidTracker('udp://[::1]:1234/announce'), isTrue);
    expect(isValidTracker('https://tracker.test/announce?pass=ab'), isTrue);
    for (final url in [
      'udp://tracker.test/announce',
      'udp://tracker.test:0/announce',
      'http://tracker.test:65536',
      'https://user:pw@tracker.test/',
      'https://tracker.test/#fragment',
      'https://tracker.test/?Peer_ID=value',
      'https://tracker.test/?%69nfo_hash=value',
      'https://tracker.test/${'a' * 4096}',
    ]) {
      expect(isValidTracker(url), isFalse, reason: url);
    }
    expect(maxTrackers, 512);
    await expectLater(
      EngineConfig.instance.saveTrackers(List.generate(513, (i) => 'http://tracker.test/$i')),
      throwsFormatException,
    );
  });
  test('关闭代理不发送凭据，无认证时不带用户名密码，IPv6 地址不包含方括号', () {
    expect(const ProxySettings(BtProxyType.none, 'bad/address', 0, 'test', 'secret').request, isNull);
    expect(const ProxySettings(BtProxyType.http, ' example.test ', 8080, '', '').request, {
      'type': 'http',
      'host': 'example.test',
      'port': 8080,
    });
    expect(const ProxySettings(BtProxyType.socks5, '[2001:db8::1]', 1080, 'a:b', 'p@ss').request, {
      'type': 'socks5',
      'host': '2001:db8::1',
      'port': 1080,
      'username': 'a:b',
      'password': 'p@ss',
    });
  });

  test('代理主机拒绝带端口、非标准 IP 和可被 URL 解析器解释成 IP 的域名', () {
    for (final host in ['127.0.0.1', 'localhost', 'proxy-a.example.', '::1', '[::1]', '2001:db8::1']) {
      expect(ProxySettings(BtProxyType.http, host, 1, '', '').error, isNull, reason: host);
    }
    for (final host in [
      '',
      'http://host',
      'host:8080',
      'user@host',
      'a/b',
      'a b',
      '-foo.bar',
      'foo-.bar',
      'a..b',
      '127.1',
      '01.0.0.1',
      '256.0.0.1',
      'foo.123',
      '0x7f000001',
      'foo.0xff.',
      '[localhost]',
      '::::',
      '${'a' * 64}.com',
    ]) {
      final proxy = ProxySettings(BtProxyType.http, host, 65535, '', '');
      expect(proxy.error, isNotNull, reason: host);
      expect(() => proxy.request, throwsFormatException);
    }
  });

  test('代理认证成对输入，SOCKS5 按 UTF-8 字节校验', () {
    for (final type in [BtProxyType.socks5, BtProxyType.http]) {
      for (final (username, password) in [('u', ''), ('', 'p'), ('u\n', 'p'), ('u', 'p\x00')]) {
        expect(ProxySettings(type, 'proxy', 80, username, password).error, isNotNull);
      }
      for (final port in [0, 65536]) {
        expect(ProxySettings(type, 'proxy', port, '', '').error, isNotNull);
      }
    }
    expect(const ProxySettings(BtProxyType.http, 'proxy', 80, 'u:name', 'p').error, isNotNull);
    expect(ProxySettings(BtProxyType.socks5, 'proxy', 80, '字' * 85, 'p').error, isNull);
    expect(ProxySettings(BtProxyType.socks5, 'proxy', 80, '字' * 86, 'p').error, isNotNull);
    expect(ProxySettings(BtProxyType.socks5, 'proxy', 80, 'u', '字' * 86).error, isNotNull);
  });

  test('读取 SOCKS5 和 HTTP，损坏的代理配置阻止启动，明确关闭后可恢复', () async {
    SharedPreferences.setMockInitialValues({
      'bt_proxy_type': 'socks5',
      'proxy_host': 'localhost',
      'proxy_port': 1080,
      'proxy_username': 'u',
      'proxy_password': 'p',
      'proxy_auth_enabled': false,
      'bt_trackers': ['udp://tracker.test:80', 'udp://tracker.test:80', 'bad', 'https://tracker.test/path'],
    });
    final store = await LocalStore.instance;
    final prefs = await SharedPreferences.getInstance();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => '/test');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final engine = EngineConfig.instance;
    await engine.initialize();
    expect(engine.btProxyType, BtProxyType.socks5);
    expect(engine.seedRatioLimit, 0);
    expect(engine.seedingEnabled, isTrue);
    expect(engine.proxyError, contains('不支持下载代理'));
    expect(await engine.apply(), 3);
    await prefs.setInt('seed_ratio_limit', 3);
    expect(engine.trackers, ['udp://tracker.test:80', 'https://tracker.test/path']);
    expect(ProxySettings.read(store).request, {'type': 'socks5', 'host': 'localhost', 'port': 1080});
    await prefs.setString('bt_proxy_type', 'http');
    await prefs.setBool('proxy_auth_enabled', true);
    expect(ProxySettings.read(store).request, {
      'type': 'http',
      'host': 'localhost',
      'port': 1080,
      'username': 'u',
      'password': 'p',
    });
    await prefs.setString('proxy_host', '127.1');
    await engine.initialize();
    expect(engine.seedRatioLimit, 3);
    expect(engine.proxyError, isNotNull);
    expect(await engine.apply(), 3);
    await prefs.setInt('proxy_host', 42);
    await prefs.setString('bt_trackers', 'bad');
    await engine.initialize();
    expect(engine.proxyError, isNotNull);
    expect(await engine.apply(), 3);
    await engine.disableProxy();
    await engine.initialize();
    expect(engine.proxyError, isNull);
    expect(engine.btProxyType, BtProxyType.none);
    expect(ProxySettings.read(store).request, isNull);
    expect(engine.trackers, isEmpty);
  });
}
