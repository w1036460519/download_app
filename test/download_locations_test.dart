import 'dart:convert';
import 'dart:io';

import 'package:download_app/settings_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('升级后保留设置中的默认下载位置', () async {
    final root = await Directory.systemTemp.createTemp('download-roots-');
    addTearDown(() => root.delete(recursive: true));
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final moved = await root.createTemp('moved-');
    final other = await root.createTemp('other-');
    final old = Directory.fromUri(root.uri.resolve('old')).path;
    Map<String, String> location(String path, String alias) => {
      'source': 'directPath',
      'path': path,
      'original_path': alias,
    };
    SharedPreferences.setMockInitialValues({
      'download_locations_v2': jsonEncode({
        'selected': 'custom:a',
        'locations': {
          'custom:a': location(moved.path, old),
          'custom:b': location(other.path, old),
          'custom:c': location(root.path, '$old-unique'),
        },
      }),
    });
    final settings = SettingsManager.instance;
    await settings.initialize();
    expect(settings.effectiveDownloadPath, moved.path);
    expect(await settings.resolveDownloadPath(), root.path);
    expect(settings.effectiveDownloadPath, moved.path);
    if (Platform.isMacOS || Platform.isWindows) {
      const storage = MethodChannel('leopard/storage');
      var picked = moved.path;
      messenger.setMockMethodCallHandler(storage, (call) async => {'path': picked, 'bookmark': 'token'});
      addTearDown(() => messenger.setMockMethodCallHandler(storage, null));
      expect(await settings.selectDownloadFolder(), isTrue);
      picked = root.path;
      expect(await settings.pickTaskFolder(), root.path);
      expect(settings.effectiveDownloadPath, moved.path);
      picked = other.path;
      expect(await settings.pickTaskFolder(), other.path);
      expect(settings.effectiveDownloadPath, moved.path);
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(prefs.getString('download_locations_v2')!);
      expect(stored['preferred'], moved.path);
      expect(stored['grants'], hasLength(1));
    }
  });
}
