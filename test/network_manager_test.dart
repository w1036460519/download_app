import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:download_app/engine/download_engine_binding.dart' show DownloadEngineBinding;
import 'package:download_app/network_manager.dart';
import 'package:download_app/settings_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Connectivity implements Connectivity {
  var events = StreamController<List<ConnectivityResult>>.broadcast(sync: true);
  final readings = <FutureOr<List<ConnectivityResult>>>[];
  int checks = 0;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => events.stream;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async {
    if (!events.hasListener) throw StateError('未订阅就开始查询');
    checks++;
    return readings.removeAt(0);
  }
}

void main() {
  testWidgets('初次检测失败保持离线，监听仍可提前恢复并取消重试', (tester) async {
    final source = _Connectivity();
    final changes = <NetworkType>[];
    final monitor = MobileNetworkMonitor(source, changes.add);
    source.readings.add(Future.error(PlatformException(code: 'unavailable')));
    await monitor.refresh();
    expect(changes, [NetworkType.none]);
    expect(source.events.hasListener, isTrue);
    source.events.add([ConnectivityResult.mobile]);
    await tester.pump(const Duration(seconds: 35));
    expect(changes, [NetworkType.none, NetworkType.mobile]);
    expect(source.checks, 1);
    monitor.close();
    await source.events.close();
  });

  testWidgets('切到蜂窝时丢弃迟到的 Wi-Fi 结果，销毁后不更新策略', (tester) async {
    final source = _Connectivity();
    final changes = <NetworkType>[];
    final monitor = MobileNetworkMonitor(source, changes.add);
    final first = Completer<List<ConnectivityResult>>();
    final second = Completer<List<ConnectivityResult>>();
    source.readings.addAll([first.future, second.future]);
    final checking = monitor.refresh();
    source.events.add([ConnectivityResult.mobile]);
    first.complete([ConnectivityResult.wifi]);
    await checking;
    final foreground = monitor.refresh();
    monitor.close();
    second.complete([ConnectivityResult.ethernet]);
    await foreground;
    expect(changes, [NetworkType.mobile]);
    expect(source.events.hasListener, isFalse);
    await source.events.close();
  });

  testWidgets('查询超时和监听异常保持离线，重试会重新订阅，停止后清除计时器', (tester) async {
    final source = _Connectivity();
    final changes = <NetworkType>[];
    final monitor = MobileNetworkMonitor(source, changes.add);
    final stalled = Completer<List<ConnectivityResult>>();
    source.readings.addAll([
      stalled.future,
      [ConnectivityResult.wifi],
      [ConnectivityResult.mobile],
    ]);
    final checking = monitor.refresh();
    await tester.pump(const Duration(seconds: 3));
    await checking;
    expect(changes, [NetworkType.none]);
    await tester.pump(const Duration(seconds: 1));
    expect(changes.last, NetworkType.wifi);
    source.events.addError(PlatformException(code: 'lost'));
    await tester.pump();
    expect(changes.last, NetworkType.none);
    await source.events.close();
    source.events = StreamController<List<ConnectivityResult>>.broadcast(sync: true);
    await tester.pump(const Duration(seconds: 1));
    expect(source.events.hasListener, isTrue);
    expect(changes.last, NetworkType.mobile);
    stalled.complete([ConnectivityResult.wifi]);
    await tester.pump();
    expect(changes.last, NetworkType.mobile);
    await source.events.close();
    expect(changes.last, NetworkType.none);
    monitor.close();
    await tester.pump(const Duration(seconds: 35));
    expect(source.checks, 3);
  });

  test('偏好保存失败保持禁网，拒绝未保存的蜂窝授权，旧回执不能覆盖最新限制', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const prefs = MethodChannel('plugins.flutter.io/shared_preferences');
    const provider = MethodChannel('plugins.flutter.io/path_provider');
    final root = await Directory.systemTemp.createTemp('network-preferences-');
    final stored = <String, Object>{'flutter.client_id': 'test', 'flutter.nickname': 'tester'};
    final writes = <FutureOr<bool>>[];
    messenger.setMockMethodCallHandler(provider, (_) async => root.path);
    messenger.setMockMethodCallHandler(prefs, (call) async {
      if (call.method == 'getAll') return stored;
      if (call.method != 'setBool') return true;
      final result = await writes.removeAt(0);
      if (result) stored[call.arguments['key'] as String] = call.arguments['value'] as bool;
      return result;
    });
    addTearDown(() async {
      NetworkManager.instance.destroy();
      DownloadEngineBinding.destroy();
      messenger.setMockMethodCallHandler(prefs, null);
      messenger.setMockMethodCallHandler(provider, null);
      await root.delete(recursive: true);
    });
    final settings = SettingsManager.instance;
    await settings.initialize();
    writes.add(false);
    settings.networkDisabled = true;
    expect(settings.networkDisabled, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(settings.networkSaveFailed, isTrue);
    writes.add(false);
    settings.networkDisabled = false;
    expect(settings.networkDisabled, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(settings.networkDisabled, isTrue);
    await settings.initialize();
    expect(settings.networkDisabled, isTrue);
    writes.add(true);
    settings.networkDisabled = false;
    await Future<void>.delayed(Duration.zero);
    expect(settings.networkDisabled, isFalse);
    expect(settings.networkSaveFailed, isFalse);
    writes.add(false);
    expect(await settings.saveMobileNetwork(true), isFalse);
    expect(settings.mobileNetworkEnabled, isNot(true));
    expect(settings.networkSaveFailed, isTrue);
    final first = Completer<bool>();
    writes.addAll([first.future, true]);
    final enable = settings.saveMobileNetwork(true);
    await Future<void>.delayed(Duration.zero);
    expect(settings.mobileNetworkEnabled, isNot(true));
    final disable = settings.saveMobileNetwork(false);
    first.complete(true);
    expect(await enable, isFalse);
    expect(await disable, isTrue);
    expect(settings.networkSaveFailed, isFalse);
    expect(settings.mobileNetworkEnabled, isFalse);
    expect(stored['flutter.mobile_network_enabled'], isFalse);
  });
}
