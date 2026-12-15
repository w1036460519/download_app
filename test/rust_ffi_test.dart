import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:download_app/engine/download_wrapper_binding.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the App loads the Rust native ABI and exchanges JSON tasks and events', () async {
    final directory = await Directory.systemTemp.createTemp('下载-bridge-');
    DownloadWrapperBinding.initialize();
    try {
      expect(DownloadWrapperBinding.setNetworkPolicy(networkType: 2, allowMobileData: false), 0);
      expect(await DownloadWrapperBinding.setConfig(clientId: 'bridge-test', documentPath: directory.path), 0);

      expect(File('${directory.path}/application/db/tasks.sqlite3').existsSync(), isTrue);
      expect(Directory('${directory.path}/application/logs').existsSync(), isTrue);

      final paused = Completer<TaskSnapshot>();
      final resumed = Completer<TaskSnapshot>();
      final deleted = Completer<TaskSnapshot>();
      const url = 'https://example.invalid/测试?name="file"';
      DownloadWrapperBinding.setProgressCallback((task) {
        if (task.key.naturalKey != url) return;
        if (task.isDelete && !deleted.isCompleted) {
          deleted.complete(task);
        } else if (task.status == TaskStatus.paused && !paused.isCompleted) {
          paused.complete(task);
        } else if (task.status == TaskStatus.queued && paused.isCompleted && !resumed.isCompleted) {
          resumed.complete(task);
        }
      });

      const key = TaskKey(clientId: 'bridge-test', keyType: kKeyTypeHttp, naturalKey: url);
      expect(DownloadWrapperBinding.addTask(savePath: '${directory.path}/download', url: url).isSuccess, isTrue);
      expect(DownloadWrapperBinding.pauseTask(key).code, DwReason.none);
      expect((await paused.future.timeout(const Duration(seconds: 5))).key, key);
      expect(DownloadWrapperBinding.resumeTask(key).code, DwReason.none);
      expect((await resumed.future.timeout(const Duration(seconds: 5))).key, key);
      expect(DownloadWrapperBinding.listTasks().single.key, key);
      expect(DownloadWrapperBinding.getTask(key).data?.snapshot.key.naturalKey, url);

      final seedFile = await File('${directory.path}/picked.torrent')
          .writeAsString('d4:infod6:lengthi1e4:name5:a.txt12:piece lengthi64e6:pieces20:00000000000000000000ee');
      final seed = await DownloadWrapperBinding.parseTorrentFile(seedFile.path);
      expect(seed.isSuccess, isTrue, reason: seed.message);
      expect(seed.data?.name, 'a.txt');
      expect(seed.data?.files.single.name, 'a.txt');
      final infoHash = seed.data!.infoHash;
      expect(await Directory('${directory.path}/torrent').exists(), isFalse);
      final added = DownloadWrapperBinding.addTorrentTask(
        savePath: '${directory.path}/custom',
        torrentFile: seedFile.path,
        infoHash: infoHash,
      );
      expect(added.isSuccess, isTrue, reason: added.message);
      final saved = File('${directory.path}/torrent/$infoHash.torrent');
      expect(await saved.readAsString(), await seedFile.readAsString());
      await seedFile.delete();
      final seedKey = TaskKey(clientId: 'bridge-test', keyType: kKeyTypeBt, naturalKey: infoHash);
      final details = DownloadWrapperBinding.getTask(seedKey).data;
      expect(details?.torrentPath, saved.path);
      expect(details?.snapshot.status, TaskStatus.queued);
      expect(details?.snapshot.savePath, '${directory.path}/custom');
      expect(details?.files.single.name, 'a.txt');
      final cached = await DownloadWrapperBinding.parseMagnet('magnet:?xt=urn:btih:$infoHash');
      expect(cached.data?.torrentPath, saved.path);
      expect(cached.data?.infoHash, infoHash);
      expect(DownloadWrapperBinding.deleteTask(seedKey).code, DwReason.none);
      final addedFromArchive = DownloadWrapperBinding.addTorrentTask(
        savePath: '${directory.path}/custom',
        torrentFile: cached.data?.torrentPath,
        infoHash: cached.data?.infoHash,
      );
      expect(addedFromArchive.isSuccess, isTrue, reason: addedFromArchive.message);
      expect(DownloadWrapperBinding.getTask(seedKey).data?.torrentPath, saved.path);
      expect(DownloadWrapperBinding.deleteTask(seedKey).code, DwReason.none);

      expect(DownloadWrapperBinding.getFiles(directory.path).isSuccess, isTrue);

      expect(DownloadWrapperBinding.deleteTask(key).code, DwReason.none);
      expect((await deleted.future.timeout(const Duration(seconds: 5))).key, key);
      expect(DownloadWrapperBinding.listTasks(), isEmpty);

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      try {
        final requested = Completer<void>();
        server.listen((request) {
          if (!requested.isCompleted) requested.complete();
          request.response.contentLength = 2;
          request.response.write('ok');
          unawaited(request.response.close());
        });
        final mobileUrl = 'http://127.0.0.1:${server.port}/mobile';
        final mobileKey = TaskKey(clientId: 'bridge-test', keyType: kKeyTypeHttp, naturalKey: mobileUrl);
        expect(
          DownloadWrapperBinding.addTask(savePath: '${directory.path}/download', url: mobileUrl).isSuccess,
          isTrue,
        );
        expect(DownloadWrapperBinding.getTask(mobileKey).data?.snapshot.status, TaskStatus.queued);
        expect(requested.isCompleted, isFalse);
        expect(DownloadWrapperBinding.setNetworkPolicy(networkType: 2, allowMobileData: true), 0);
        await requested.future.timeout(const Duration(seconds: 5));
      } finally {
        DownloadWrapperBinding.destroy();
        await server.close(force: true);
      }
    } finally {
      DownloadWrapperBinding.destroy();
      await directory.delete(recursive: true);
    }
  }, skip: Platform.environment['DW_LIB_PATH'] == null);
  test('HTTP 分片通过回调更新，暂停并重启服务后从数据库还原', () async {
    final dir = await Directory.systemTemp.createTemp('parts-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    const size = 9 * 1024 * 1024;
    final url = 'http://127.0.0.1:${server.port}/sample.bin';
    final key = TaskKey(clientId: 'parts', keyType: kKeyTypeHttp, naturalKey: url);
    final release = Completer<void>();
    server.listen((request) async {
      final range = request.headers.value('range')!.substring(6).split('-').map(int.parse).toList();
      final length = range.last - range.first + 1;
      final response = request.response;
      response.statusCode = 206;
      response.headers.set('etag', '"sample"');
      response.headers.set('content-range', 'bytes ${range.first}-${range.last}/$size');
      response.contentLength = length;
      try {
        final first = length.clamp(0, 65536);
        response.add(Uint8List(first));
        await response.flush();
        if (length > first) {
          await release.future;
          response.add(Uint8List(length - first));
        }
        await response.close();
      } on IOException {
        // 暂停时引擎主动断开未完成的分片。
      }
    });
    Future<void> start() async {
      DownloadWrapperBinding.initialize();
      expect(await DownloadWrapperBinding.setConfig(clientId: 'parts', documentPath: dir.path), 0);
    }

    TaskSnapshot read() => DownloadWrapperBinding.getTask(key).data!.snapshot;
    try {
      await start();
      final live = Completer<TaskSnapshot>();
      DownloadWrapperBinding.setProgressCallback((s) {
        if (!live.isCompleted &&
            s.httpParts.length == 3 &&
            s.httpParts.every((part) => part.downloaded > 0) &&
            s.downloadRateHistory.isNotEmpty) {
          live.complete(s);
        }
      });
      expect(DownloadWrapperBinding.addTask(savePath: '${dir.path}/download', url: url).isSuccess, isTrue);
      final active = await live.future.timeout(const Duration(seconds: 8));
      expect(active.downloadRateHistory, hasLength(100));
      expect(active.uploadRateHistory, isEmpty);
      expect(DownloadWrapperBinding.pauseTask(key).code, DwReason.none);
      final paused = read();
      expect(paused.status, TaskStatus.paused);
      expect(paused.httpParts.map((p) => p.downloaded), [65536, 65536, 65536]);
      DownloadWrapperBinding.destroy();
      await start();
      final restored = read();
      expect(restored.status, TaskStatus.paused);
      expect(
        restored.httpParts.map((p) => (p.start, p.end, p.downloaded)),
        paused.httpParts.map((p) => (p.start, p.end, p.downloaded)),
      );
      expect(restored.downloadRateHistory, paused.downloadRateHistory);
      release.complete();
      expect(DownloadWrapperBinding.resumeTask(key).code, DwReason.none);
      for (var i = 0; i < 100 && read().status != TaskStatus.completed; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      final done = read();
      expect(done.status, TaskStatus.completed);
      expect(done.httpParts, hasLength(3));
      expect(done.httpParts.every((p) => p.downloaded == p.end - p.start), isTrue);
    } finally {
      if (!release.isCompleted) release.complete();
      DownloadWrapperBinding.destroy();
      await server.close(force: true);
      await dir.delete(recursive: true);
    }
  }, skip: Platform.environment['DW_LIB_PATH'] == null);
  test('HTTP 重定向后连接失败，错误链同时写入回调和引擎日志', () async {
    final dir = await Directory.systemTemp.createTemp('http-log-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final target = 'http://127.0.0.1:${closed.port}/file';
    await closed.close();
    server.listen((request) {
      request.response.statusCode = 302;
      request.response.headers.set('Location', target);
      unawaited(request.response.close());
    });
    final url = 'http://127.0.0.1:${server.port}/redirect';
    try {
      DownloadWrapperBinding.initialize();
      expect(await DownloadWrapperBinding.setConfig(clientId: 'diagnostics', documentPath: dir.path), 0);
      final failure = Completer<TaskSnapshot>();
      DownloadWrapperBinding.setProgressCallback((s) {
        if (s.status == TaskStatus.error && !failure.isCompleted) failure.complete(s);
      });
      expect(DownloadWrapperBinding.addTask(savePath: '${dir.path}/download', url: url).isSuccess, isTrue);
      final failed = await failure.future.timeout(const Duration(seconds: 8));
      expect(failed.lastError, contains(' -> '));
      DownloadWrapperBinding.destroy();
      final logs = Directory('${dir.path}/application/logs')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.jsonl'))
          .expand((f) => f.readAsLinesSync())
          .map(jsonDecode)
          .cast<Map<String, dynamic>>()
          .toList();
      final error = logs.firstWhere((e) => e['operation'] == 'http_network');
      // 重定向过程只记录 DEBUG。通过最终连接失败的端口确认已跟随 302。
      expect(error['detail'], contains('127.0.0.1:${Uri.parse(target).port}'));
      expect(error['stage'], 'send');
      expect(error['is_connect'], true);
      expect(error['url'], url);
      expect(error['range'], 'bytes=0-0');
      expect(error['root_cause'], isNotEmpty);
      expect(failed.lastError, contains(error['root_cause']));
      expect(error['elapsed_ms'], isA<int>());
    } finally {
      DownloadWrapperBinding.destroy();
      await server.close(force: true);
      await dir.delete(recursive: true);
    }
  }, skip: Platform.environment['DW_LIB_PATH'] == null);
}
