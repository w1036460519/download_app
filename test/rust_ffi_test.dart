import 'dart:async';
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
    late StreamController<List<TaskSnapshot>> updates;
    final visible = <TaskKey, TaskSnapshot>{};
    final body = utf8.encode('native download sample\n' * 1500);

    setUp(() async {
      visible.clear();
      updates = StreamController<List<TaskSnapshot>>.broadcast();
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
      await updates.close();
      await origin.close(force: true);
      await dir.delete(recursive: true);
    });

    Future<void> boot({bool online = true, int ratio = 0, bool share = true, List<String> trackers = const []}) async {
      expect(await Binding.setNetworkPolicy(networkType: online ? 1 : 0, allowMobileData: false), 0);
      expect(
        await Binding.setConfig(
          clientId: 'ffi',
          documentPath: dir.path,
          loopbackOnly: true,
          maxRetries: 0,
          trackers: trackers,
          seedRatioLimit: ratio,
          seedingEnabled: share,
        ),
        0,
      );
      await Binding.subscribeTasks(
        (item) {
          if (item.isDelete) {
            visible.remove(item.key);
          } else {
            visible[item.key] = item;
          }
          updates.add(visible.values.toList());
        },
        (items) {
          visible
            ..clear()
            ..addEntries(items.map((item) => MapEntry(item.key, item)));
          updates.add(items);
        },
      );
    }

    Future<void> add(String link) async {
      final r = await Binding.addTask(url: link, savePath: dir.path);
      expect(r.code, 0, reason: r.message);
    }

    Future<List<TaskSnapshot>> waitFor(TaskStatus expected) async {
      bool matches(List<TaskSnapshot> tasks) => tasks.isNotEmpty && tasks.every((item) => item.status == expected);
      final current = visible.values.toList();
      if (matches(current)) return current;
      return updates.stream
          .firstWhere(matches)
          .timeout(
            const Duration(seconds: 6),
            onTimeout: () {
              fail('等待 $expected 事件超时，当前为 ${visible.values.map((s) => (s.status, s.lastError, s.totalDone))}');
            },
          );
    }

    test('默认 Tracker 与规范化磁链分离，重启与重复提交不合并不同地址', () async {
      final tracker = '$base/announce';
      const a = 'magnet:?xt=urn:btih:387ac91166be0de3f6ab61abc032c9f12e3531c1';
      final b = '$a&tr=${Uri.encodeQueryComponent(tracker)}';
      final normalized = '$a&tr=$tracker';
      await boot(online: false, trackers: [tracker]);
      await add(a);
      await add(b);
      await add(normalized);
      await add(a);
      final before = await Binding.listTasks();
      expect(before.map((t) => t.magnetLink), unorderedEquals([a, normalized]));
      expect(before.map((t) => t.key.kernelId).toSet(), hasLength(2));
      final paused = before.firstWhere((t) => t.magnetLink == a);
      expect((await Binding.pauseTask(paused.key)).code, DwReason.none);
      Binding.destroy();
      await boot(online: false);
      await add(a);
      await add(b);
      final after = await Binding.listTasks();
      expect(after.map((t) => t.key), unorderedEquals(before.map((t) => t.key)));
      expect(after.firstWhere((t) => t.key == paused.key).status, TaskStatus.paused);
      expect(calls, 0);
    });

    test('离线提交整串编码、粘贴转义、长 Tracker 列表时只创建一个规范化实例', () async {
      await boot(online: false);
      const hash = '387ac91166be0de3f6ab61abc032c9f12e3531c1';
      final address = [
        'magnet:?xt=urn:btih:$hash&dn=33',
        'tr=udp://missing.invalid/announce',
        for (var i = 1; i < 512; i++) 'tr=udp://t$i.invalid:6969/announce',
        'tr=$base/announce',
      ].join('&');
      await add(address.replaceAll('://', r'\://'));
      await add(Uri.encodeComponent(address));
      await add(address);
      final only = (await Binding.listTasks()).single;
      expect(only.magnetLink, address);
      expect(only.name, '33');
      expect(calls, 0);
    });

    test('只去掉整行两端空白，协议参数内的空格和签名按原样保留并可重启', () async {
      await boot(online: false);
      final urls = [
        '$base/HTTP  任务?a=  x  &a= y &sig=%2F+%2B%3D%26#part',
        'magnet:?xt=urn:btih:387ac91166be0de3f6ab61abc032c9f12e3531c1&dn= 字  幕 &extra= y%20',
        'ed2k://|file|  示例 +  文件 |1|BDE52CB31DE33E46245E05FBDBD6FB24|/',
      ];
      for (final link in urls) {
        await add(' \t$link \r\n');
        await add(Uri.encodeComponent(link));
      }
      final items = await Binding.listTasks();
      expect(items.map((task) => task.key.naturalKey), unorderedEquals(urls));
      Binding.destroy();
      await boot(online: false);
      final restored = await Binding.listTasks();
      expect(restored.map((item) => item.key), unorderedEquals(items.map((item) => item.key)));
      expect(calls, 0);
    });

    test('无效默认站点不阻止磁链入库，ED2K 复制使用规范化地址', () async {
      await boot(online: false, trackers: ['$base/announce#fragment']);
      const magnet = 'magnet:?xt=urn:btih:387ac91166be0de3f6ab61abc032c9f12e3531c1';
      const ed = 'ED2K://|FILE|A|1|BDE52CB31DE33E46245E05FBDBD6FB24|/';
      await add(magnet);
      await add(ed);
      const normalized = 'ed2k://|file|A|1|BDE52CB31DE33E46245E05FBDBD6FB24|/';
      await add(normalized);
      expect((await Binding.listTasks()).map((t) => t.key.naturalKey), unorderedEquals([magnet, normalized]));
      expect(calls, 0);
    });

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
        expect(t.sessionDownload, isNull);
        expect(t.recoverableBytes, body.length);
        expect(t.verifiedBytes, body.length);
        expect(d.data!.snapshot.sessionDownload, body.length);
        expect(d.data!.snapshot.sessionUpload, isNull);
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
      final failed = (await waitFor(TaskStatus.error)).single;
      final key = failed.key;
      expect(failed.failureKind, 'http_status');
      expect(failed.httpStatus, 503);
      final detail = (await Binding.getTask(key)).data!.snapshot;
      expect(detail.failureKind, failed.failureKind);
      expect(detail.httpStatus, 503);
      final before = calls;
      await add('$base/fail.bin');
      final existing = (await Binding.listTasks()).single;
      expect(existing.key, key);
      expect(existing.status, TaskStatus.error);
      expect(calls, before);
      status = 200;
      expect((await Binding.resumeTask(key)).code, DwReason.none);
      expect((await waitFor(TaskStatus.completed)).single.key, key);
    });

    test('全局开关不覆盖单任务停止，倍率调整和重启后仍然有效', () async {
      const magnet = 'magnet:?xt=urn:btih:387ac91166be0de3f6ab61abc032c9f12e3531c1';
      const ed = 'ed2k://|file|ed|1|BDE52CB31DE33E46245E05FBDBD6FB24|/';
      await boot(online: false);
      await add(magnet);
      await add(ed);
      await add('$base/http');
      final rows = await Binding.listTasks();
      final bt = rows.singleWhere((t) => t.key.keyType == kKeyTypeBt).key;
      final ed2k = rows.singleWhere((t) => t.key.keyType == kKeyTypeEd2k).key;
      final http = rows.singleWhere((t) => t.key.keyType == kKeyTypeHttp).key;
      Future<TaskSnapshot> detail(TaskKey key) async => (await Binding.getTask(key)).data!.snapshot;
      expect((await Binding.setSharingStopped(http, true)).code, 3);
      expect((await Binding.setSharingStopped(bt, true)).isSuccess, isTrue);
      expect((await Binding.pauseTask(bt)).code, DwReason.none);
      await boot(online: false, share: false, ratio: 3);
      expect((await detail(bt)).sharingStoppedByUser, isTrue);
      expect((await detail(ed2k)).sharingStoppedByUser, isFalse);
      expect((await detail(ed2k)).share, 'Stopped');
      Binding.destroy();
      await boot(online: false, ratio: 3);
      final stopped = await detail(bt);
      expect(stopped.status, TaskStatus.paused);
      expect(stopped.sessionDownload, 0);
      expect(stopped.sessionUpload, 0);
      expect(stopped.sharingStoppedByUser, isTrue);
      expect(stopped.share, 'Stopped');
      expect((await detail(ed2k)).share, isNot('Stopped'));
      expect((await Binding.setSharingStopped(ed2k, true)).isSuccess, isTrue);
      await boot(online: false, share: false);
      expect((await Binding.setSharingStopped(bt, false)).isSuccess, isTrue);
      expect((await detail(bt)).sharingStoppedByUser, isFalse);
      expect((await detail(bt)).share, 'Stopped');
      await boot(online: false);
      expect((await detail(bt)).status, TaskStatus.paused);
      expect((await detail(bt)).share, 'Paused');
      expect((await detail(ed2k)).sharingStoppedByUser, isTrue);
      expect((await Binding.deleteTask(ed2k)).code, DwReason.none);
      await add(ed);
      final replacement = (await Binding.listTasks()).singleWhere((t) => t.key.keyType == kKeyTypeEd2k);
      expect(replacement.key, isNot(ed2k));
      expect(replacement.sharingStoppedByUser, isFalse);
      expect((await Binding.setSharingStopped(ed2k, true)).isSuccess, isFalse);
      expect((await detail(replacement.key)).sharingStoppedByUser, isFalse);
      expect(calls, 0);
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

    test('ED2K、磁链和种子恢复，切换分享策略，种子原件移除后仍能恢复文件清单', () async {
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
      final added = await Binding.addTorrentTask(torrentFile: file.path, preview: preview.data!, savePath: dir.path);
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
          expect(await file.exists(), isFalse);
          expect(d.data!.files.single.name, 'x');
        }
        expect((await Binding.deleteTask(item.key)).code, DwReason.none);
      }
    });
  }, skip: Platform.environment['DW_LIB_PATH'] == null);
}
