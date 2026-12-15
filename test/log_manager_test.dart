import 'dart:io';

import 'package:download_app/log_manager.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
