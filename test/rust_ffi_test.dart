import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:download_app/engine/download_engine_binding.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

typedef Binding = DownloadEngineBinding;

void main() {
  group('kernel v1 发布库', () {
    late Directory dir;
    late HttpServer origin;
    late String base;
    late int calls;
    late int status;
    final body = utf8.encode('native download sample\n' * 1500);

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('kernel-ffi-');
      calls = 0;
      status = 200;
      origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = 'http://127.0.0.1:${origin.port}';
      origin.listen((req) async {
        calls++;
        req.response.statusCode = status;
        req.response.contentLength = body.length;
        req.response.add(body);
        await req.response.close();
      });
    });

    tearDown(() async {
      Binding.destroy();
      await origin.close(force: true);
      await dir.delete(recursive: true);
    });

    Future<void> boot({bool online = true, int ratio = 0, bool share = true}) async {
      expect(await Binding.setNetworkPolicy(networkType: online ? 1 : 0, allowMobileData: false), 0);
      expect(
        await Binding.setConfig(
          clientId: 'ffi',
          documentPath: dir.path,
          loopbackOnly: true,
          maxRetries: 0,
          seedRatioLimit: ratio,
          seedingEnabled: share,
        ),
        0,
      );
    }

    Future<void> add(String link) async {
      final r = await Binding.addTask(url: link, savePath: dir.path);
      expect(r.code, 0, reason: r.message);
    }

    Future<List<TaskSnapshot>> waitFor(TaskStatus expected) async {
      var tasks = <TaskSnapshot>[];
      for (var i = 0; i < 120; i++) {
        tasks = await Binding.listTasks();
        if (tasks.isNotEmpty && tasks.every((s) => s.status == expected)) return tasks;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      fail('等待 $expected 超时，当前为 ${tasks.map((s) => (s.status, s.lastError, s.totalDone))}');
    }

    test('拒绝未支持的代理配置，不回退直连', () async {
      expect(await Binding.setConfig(clientId: 'ffi', documentPath: dir.path, proxy: const {'type': 'http'}), 3);
      expect((await Binding.addTask(url: '$base/a', savePath: dir.path)).isSuccess, isFalse);
      expect(calls, 0);
    });

    test('离线及蜂窝限制，按地址区分同名文件，删除和清理语义不同', () async {
      await boot(online: false);
      await Future.wait([add('$base/a.bin?s=1'), add('$base/a.bin?s=2'), add('$base/a.bin?s=1')]);
      final pending = await Binding.listTasks();
      expect(pending, hasLength(2));
      expect(pending.map((s) => s.name).toSet(), hasLength(2));
      expect(pending.map((s) => s.key.kernelId).toSet(), hasLength(2));
      expect(await Binding.setNetworkPolicy(networkType: 2, allowMobileData: false), 0);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(calls, 0);
      expect(await Binding.setNetworkPolicy(networkType: 2, allowMobileData: true), 0);
      final tasks = await waitFor(TaskStatus.completed);
      final local = await Binding.getFiles(dir.path);
      expect(local.code, 0, reason: local.message);
      final outputs = local.data!.where((f) => !f.isDirectory);
      expect(outputs.map((f) => f.taskKey), unorderedEquals(tasks.map((t) => t.key)));
      expect(outputs.every((f) => f.totalDone == body.length), isTrue);
      for (final t in tasks) {
        expect(t.totalDone, body.length);
        final d = await Binding.getTask(t.key);
        expect(d.code, 0, reason: d.message);
        expect(d.data!.snapshot.key, t.key);
        expect(d.data!.snapshot.connections, isNotNull);
        expect(d.data!.snapshot.shareLabel, isNull);
        final file = File(d.data!.files.single.fullPath);
        expect(await file.readAsBytes(), body);
        final purge = t == tasks.first;
        expect((await Binding.deleteTask(t.key, deleteFiles: purge)).code, DwReason.none);
        expect(await file.exists(), !purge);
      }
      expect(await Binding.listTasks(), isEmpty);
    });

    test('暂停后重启，保持任务号与用户意图，恢复后实际下载', () async {
      await boot(online: false);
      await add('$base/resume.bin');
      final key = (await Binding.listTasks()).single.key;
      expect((await Binding.pauseTask(key)).code, DwReason.none);
      Binding.destroy();
      await boot();
      final item = (await Binding.listTasks()).single;
      expect(item.key, key);
      expect(item.status, TaskStatus.paused);
      expect(calls, 0);
      expect((await Binding.resumeTask(key)).code, DwReason.none);
      await waitFor(TaskStatus.completed);
      expect(await File(p.join(dir.path, item.name)).readAsBytes(), body);
    });

    test('503 失败后手动继续，不新建实例', () async {
      status = 503;
      await boot();
      await add('$base/fail.bin');
      final key = (await waitFor(TaskStatus.error)).single.key;
      status = 200;
      expect((await Binding.resumeTask(key)).code, DwReason.none);
      expect((await waitFor(TaskStatus.completed)).single.key, key);
    });

    test('上传与下载独立设置，共享限速版本跨重启保留', () async {
      await boot();
      for (final up in [true, false]) {
        final r = await Binding.setLimit(upload: up, bytesPerSecond: 131072);
        expect(r.code, 0, reason: r.message);
      }
      Binding.destroy();
      await boot();
      for (final up in [true, false]) {
        expect((await Binding.getLimit(upload: up)).data, 131072);
        final r = await Binding.setLimit(upload: up, bytesPerSecond: 0);
        expect((await Binding.getLimit(upload: up)).data, 0);
        expect(r.code, 0, reason: r.message);
      }
    });

    test('无效种子保留 Rust 参数错误码，不创建任务', () async {
      await boot(online: false);
      final file = File(p.join(dir.path, 'invalid.torrent'));
      await file.writeAsString('invalid');
      expect((await Binding.parseTorrentFile(file.path)).code, 3);
      expect(await Binding.listTasks(), isEmpty);
    });

    test('纯 v2 与混合种子预览和添加', () async {
      await boot(online: false);
      for (final hybrid in [false, true]) {
        final name = hybrid ? 'h' : 'v';
        final file = File(p.join(dir.path, '$name.torrent'));
        await file.writeAsBytes([
          ...ascii.encode('d4:infod9:file treed1:${name}d0:d6:lengthi1e11:pieces root32:'),
          ...sha256.convert([120]).bytes,
          ...ascii.encode('eee'),
          if (hybrid) ...ascii.encode('6:lengthi1e'),
          ...ascii.encode('12:meta versioni2e4:name1:${name}12:piece lengthi16384e'),
          if (hybrid) ...[
            ...ascii.encode('6:pieces20:'),
            ...sha1.convert([120]).bytes,
          ],
          ...ascii.encode('e12:piece layersdee'),
        ]);
        final preview = await Binding.parseTorrentFile(file.path);
        expect(preview.code, 0, reason: preview.message);
        expect(preview.data!.files.single.name, name);
        final r = await Binding.addTorrentTask(torrentFile: file.path, savePath: dir.path);
        expect(r.code, 0, reason: r.message);
      }
      expect((await Binding.listTasks()).map((t) => t.name), unorderedEquals(['h', 'v']));
    });

    test('ED2K、磁链和种子恢复，切换分享策略，种子原件移除后仍可读取归档', () async {
      await boot(online: false);
      final info = [
        ...ascii.encode('d6:lengthi1e4:name1:x12:piece lengthi16384e6:pieces20:'),
        ...sha1.convert([120]).bytes,
        101,
      ];
      final file = File(p.join(dir.path, 'sample.torrent'));
      await file.writeAsBytes([...ascii.encode('d4:info'), ...info, 101]);
      final preview = await Binding.parseTorrentFile(file.path);
      expect(preview.code, 0, reason: preview.message);
      expect(preview.data!.files.single.name, 'x');
      final rejected = await Binding.addTorrentTask(torrentFile: file.path, savePath: dir.path, fileIndexes: []);
      expect(rejected.code, 3);
      final added = await Binding.addTorrentTask(
        torrentFile: file.path,
        infoHash: preview.data!.infoHash,
        savePath: dir.path,
      );
      expect(added.code, 0, reason: added.message);
      await file.delete();
      await add('magnet:?xt=urn:btih:${sha1.convert(info)}');
      await add('ed2k://|file|a|1|BDE52CB31DE33E46245E05FBDBD6FB24|/');
      final first = await Binding.listTasks();
      expect(first.map((s) => s.key.keyType), unorderedEquals([kKeyTypeBt, kKeyTypeBt, kKeyTypeEd2k]));
      await boot(online: false, ratio: 3, share: false);
      Binding.destroy();
      await boot(online: false, ratio: 3, share: false);
      final second = await Binding.listTasks();
      expect(second.map((s) => s.key), unorderedEquals(first.map((s) => s.key)));
      expect(second.every((s) => s.share == 'Stopped'), isTrue);
      await boot(online: false);
      for (final item in second) {
        expect(item.status, isNot(TaskStatus.error), reason: item.lastError);
        final d = await Binding.getTask(item.key);
        expect(d.code, 0, reason: d.message);
        expect(d.data!.snapshot.shareLabel, isNotNull);
        expect(d.data!.snapshot.share, isNot('Stopped'));
        if (item.name == 'x') {
          expect(await File(d.data!.torrentPath).exists(), isTrue);
          expect(d.data!.files.single.name, 'x');
        }
        expect((await Binding.deleteTask(item.key)).code, DwReason.none);
      }
    });
  }, skip: Platform.environment['DW_LIB_PATH'] == null);
}
