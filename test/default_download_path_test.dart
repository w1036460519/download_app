import 'dart:io';

import 'package:download_app/settings_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('系统下载目录不存在时回退到 Documents/download', () async {
    final documents = await Directory.systemTemp.createTemp('documents-');
    addTearDown(() => documents.delete(recursive: true));
    final missing = Directory(p.join(documents.path, 'missing'));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'getDownloadsDirectory' ? missing.path : documents.path,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final path = await SettingsManager.instance.resolveDownloadPath();
    expect(path, p.join(documents.path, 'download'));
    expect(await Directory(path).exists(), isTrue);
    expect(await missing.exists(), isFalse);
  });
}
