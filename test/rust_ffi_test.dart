import 'dart:async';
import 'dart:io';

import 'package:download_app/engine/download_wrapper_binding.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the App loads the Rust native ABI and exchanges JSON tasks and events', () async {
    final directory = await Directory.systemTemp.createTemp('下载-bridge-');
    DownloadWrapperBinding.initialize();
    try {
      expect(DownloadWrapperBinding.setNetworkPolicy(networkType: 2, allowMobileData: false), 0);
      expect(DownloadWrapperBinding.setConfig(clientId: 'bridge-test', savePathMap: {'document': directory.path}), 0);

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
      expect(DownloadWrapperBinding.addTask(url: url).isSuccess, isTrue);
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
      expect(seed.data?.files.single.name, 'a.txt');
      final infoHash = seed.data!.infoHash;
      expect(await Directory('${directory.path}/torrent').exists(), isFalse);
      final added = DownloadWrapperBinding.addTorrentTask(torrentFile: seedFile.path, infoHash: infoHash);
      expect(added.isSuccess, isTrue, reason: added.message);
      final saved = File('${directory.path}/torrent/$infoHash.torrent');
      expect(await saved.readAsString(), await seedFile.readAsString());
      await seedFile.delete();
      final seedKey = TaskKey(clientId: 'bridge-test', keyType: kKeyTypeBt, naturalKey: infoHash);
      final details = DownloadWrapperBinding.getTask(seedKey).data;
      expect(details?.torrentPath, saved.path);
      expect(details?.snapshot.status, TaskStatus.queued);
      expect(details?.files.single.name, 'a.txt');
      final cached = await DownloadWrapperBinding.parseMagnet('magnet:?xt=urn:btih:$infoHash');
      expect(cached.data?.torrentPath, saved.path);
      expect(cached.data?.infoHash, infoHash);
      expect(DownloadWrapperBinding.deleteTask(seedKey).code, DwReason.none);
      final addedFromArchive = DownloadWrapperBinding.addTorrentTask(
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
        expect(DownloadWrapperBinding.addTask(url: mobileUrl).isSuccess, isTrue);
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
}
