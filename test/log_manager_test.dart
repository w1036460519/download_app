import 'dart:io';

import 'package:download_app/engine/engine_native.dart';
import 'package:download_app/engine/kernel_tasks.dart';
import 'package:download_app/engine/storage_diagnostics.dart';
import 'package:download_app/log_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// 此用例通过原生引擎的回环端口读写，不使用组件测试的模拟 HTTP 响应。
class _LoopbackOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Directory> logRoot() async {
    final root = await Directory.systemTemp.createTemp('log-test-');
    addTearDown(() => root.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    return root;
  }

  test('原生读取种子失败的系统码写入应用日志，不记录文件路径', () async {
    final root = await logRoot();
    final log = LogManager.instance;
    await log.initialize();
    try {
      final host = EngineHost();
      final api = await HttpOverrides.runWithHttpOverrides(
        () => host.start({'client_id': 'storage', 'document_path': root.path, 'loopback_only': true}),
        _LoopbackOverrides(),
      );
      try {
        await expectLater(
          KernelTasks(api, 'test').preview('${root.path}/hidden.torrent'),
          throwsA(isA<FileSystemException>()),
        );
      } finally {
        api.close();
        host.stop();
      }
    } finally {
      await log.destroy();
    }
    final files = Directory('${root.path}/application/logs').listSync().whereType<File>();
    final text = files.map((file) => file.readAsStringSync()).join();
    expect(text, contains('[ERROR] [宿主存储] 文件或目录不存在 op=torrent_metadata'));
    expect(text, isNot(contains('hidden.torrent')));
    expect(text, isNot(contains(root.path)));
  }, skip: Platform.environment['DW_LIB_PATH'] == null);

  test('宿主空间不足日志保留任务号和系统码，省略路径和错误原文', () {
    final code = Platform.isWindows ? 112 : 28;
    final error = FileSystemException('private message', '/secret', OSError('sensitive', code));
    final line = hostFileError('restore', error, task: 17);
    expect(line, contains('磁盘空间不足'));
    expect(line, contains('osCode=$code task=17'));
    expect(line, isNot(matches('secret|private|sensitive')));
  });

  test('日志文件无法打开时不会让异步错误中断业务', () async {
    final root = await logRoot();
    final today = DateTime.now().toIso8601String().split('T').first;
    await Directory('${root.path}/application/logs/log_$today.txt').create(recursive: true);
    final log = LogManager.instance;
    await log.initialize();
    log.e('test');
    await log.destroy();
  });

  test('清理过期和超额日志，保留当天文件和引擎日志', () async {
    final dir = await Directory.systemTemp.createTemp('download-logs-');
    addTearDown(() => dir.delete(recursive: true));
    File log(String name) => File('${dir.path}/$name')..writeAsStringSync('test');
    final expired = log('log_2026-01-01.txt');
    final boundary = log('log_2026-01-02.txt');
    final today = log('log_2026-01-31.txt');
    final engine = log('download_engine_.2026-01-01.jsonl');
    final now = DateTime(2026, 1, 31);
    await LogManager.pruneLogs(dir, now);
    expect(expired.existsSync(), isFalse);
    expect(boundary.existsSync(), isTrue);

    final file = today.openSync(mode: FileMode.append);
    file.truncateSync(32 * 1024 * 1024 + 1);
    file.closeSync();
    await LogManager.pruneLogs(dir, now);
    expect(boundary.existsSync(), isFalse);
    expect(today.existsSync(), isTrue);
    expect(engine.existsSync(), isTrue);
  });
}
