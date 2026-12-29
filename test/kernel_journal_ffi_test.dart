import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:download_app/engine/bt_tasks.dart';
import 'package:download_app/engine/models/task_snapshot.dart' show TaskKey;
import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/engine_native.dart';
import 'package:download_app/engine/kernel_files.dart';
import 'package:download_app/engine/kernel_tasks.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('由 Rust 持久化任务和文件映射', () {
    const client = 'journal';
    late Directory root;
    late String output;
    late EngineHost host;
    late EngineHttp http;
    late KernelTasks tasks;

    Future<void> boot() async {
      http = await host.start({
        'document_path': root.path,
        'client_id': client,
        'loopback_only': true,
        'start_offline': true,
        'bt_port': 6881,
        'ed2k_port': 4662,
      });
      tasks = KernelTasks(http, client);
    }

    Future<void> restart() async {
      http.close();
      host.stop();
      await boot();
    }

    setUp(() async {
      root = await Directory.systemTemp.createTemp('journal-ffi-');
      output = await downloadDirectory(p.join(root.path, 'out'));
      host = EngineHost();
      await boot();
    });

    tearDown(() async {
      http.close();
      host.stop();
      await root.delete(recursive: true);
    });

    Future<bool> hasTorrentCopy() =>
        Directory(p.join(root.path, 'application'))
            .list(recursive: true, followLinks: false)
            .any((e) => e.path.endsWith('.torrent'));

    test('添加后 Flutter 未收到回执便重启，内核快照恢复原任务，不重复占用路径', () async {
      const link = 'http://127.0.0.1:45550/a.bin';
      final id = await http.read('tasks/add', {
        'link': link,
        'directory': output,
        'share_ratio': 0,
        'trackers': [],
      }, (data) => kernelId((data as JsonObject)['task_id']));
      await restart();
      expect((await tasks.list()).single.key.kernelId, id);
      expect((await tasks.addLink(link, output)).isSuccess, isTrue);
      expect((await tasks.list()).single.key.kernelId, id);
      expect((await tasks.addLink('$link?other', output)).isSuccess, isTrue);
      expect((await tasks.list()).map((row) => row.name), unorderedEquals(['a.bin', 'a（1）.bin']));
    });

    test('清理遇同名非空目录，移除任务，保留无关文件，重启后不重试', () async {
      const url = 'http://127.0.0.1:45550/file.bin';
      expect((await tasks.addLink(url, output)).isSuccess, isTrue);
      final task = (await tasks.list()).single;
      final path = p.join(output, task.name);
      if (await File(path).exists()) await File(path).delete();
      final unrelated = await File(p.join(path, 'keep')).create(recursive: true);
      final removed = await tasks.control('Purge', task.key);
      expect(removed.isSuccess, isTrue, reason: removed.message);
      expect(await tasks.list(), isEmpty);
      await restart();
      expect(await tasks.list(), isEmpty);
      expect(await unrelated.exists(), isTrue);
    });

    test('下载目录移走后，读取列表不重建路径，也不阻塞新目录添加', () async {
      const url = 'http://127.0.0.1:45550/original';
      expect((await tasks.addLink(url, output)).isSuccess, isTrue);
      final original = (await tasks.list()).single;
      await Directory(output).rename(p.join(root.path, 'moved'));
      await restart();
      expect((await tasks.list()).single.key, original.key);
      expect(await Directory(output).exists(), isFalse);
      final other = p.join(root.path, 'other');
      expect((await tasks.addLink('$url?next', other)).isSuccess, isTrue);
      expect(await tasks.list(), hasLength(2));
    });

    List<int> info() => [
      ...ascii.encode('d6:lengthi1e4:name5:a.bin12:piece lengthi16384e6:pieces20:'),
      ...sha1.convert([120]).bytes,
      ...ascii.encode('e'),
    ];

    Future<File> seed(String name) async {
      const tracker = 'http://127.0.0.1:45550/announce?token=source';
      return File(p.join(root.path, name)).writeAsBytes([
        ...ascii.encode('d8:announce${tracker.length}:${tracker}4:info'),
        ...info(),
        ...ascii.encode('e'),
      ]);
    }

    Future<void> checkTracker(TaskKey key, String url, {required bool present}) async {
      final result = await tasks.updateTrackers(key, [url], null);
      expect(result.isSuccess, isTrue, reason: result.message);
      expect(result.data!.summary, contains(present ? '重复 1' : '新增 1'));
    }

    test('预览后移走原件，导入、恢复和删除后离线重加磁链均不需要归档，不继承 Tracker', () async {
      final file = await seed('first.torrent');
      final preview = await tasks.preview(file.path);
      final original = await file.rename(p.join(root.path, 'moved.torrent'));
      final result = await tasks.addTorrent(file.path, preview, output, null);
      expect(result.isSuccess, isTrue, reason: result.message);
      final item = (await tasks.list()).single;
      final id = item.key.kernelId!;
      expect(item.name, 'a.bin');
      expect(await hasTorrentCopy(), isFalse);
      await checkTracker(item.key, 'http://127.0.0.1:45550/announce?token=source', present: true);
      await restart();
      final restored = (await tasks.list()).single;
      expect(restored.status, isNot(TaskStatus.error), reason: restored.failureKind);
      await checkTracker(item.key, 'http://127.0.0.1:45550/announce?token=source', present: true);
      expect((await tasks.control('Purge', restored.key)).isSuccess, isTrue);
      expect(await original.exists(), isTrue);
      expect(await File(p.join(output, 'a.bin')).exists(), isFalse);
      await restart();
      final added = await tasks.addLink('magnet:?xt=urn:btih:${sha1.convert(info())}', output);
      expect(added.isSuccess, isTrue, reason: added.message);
      final cached = (await tasks.list()).single;
      expect(cached.key.kernelId, isNot(id));
      expect(cached.name, 'a.bin');
      expect((await tasks.detail(cached.key)).data!.files.single.fullPath, p.join(output, 'a.bin'));
      await checkTracker(cached.key, 'http://127.0.0.1:45550/announce?token=source', present: false);
      await restart();
      expect((await tasks.list()).single.status, isNot(TaskStatus.error));
      expect(await hasTorrentCopy(), isFalse);
    });

    test('离线变更 Tracker 后保持暂停，合并重复站点并保留通告策略', () async {
      const link = 'magnet:?xt=urn:btih:387ac91166be0de3f6ab61abc032c9f12e3531c1';
      const url = 'http://127.0.0.1:45550/a?token=secret';
      expect((await tasks.addLink(link, output)).isSuccess, isTrue);
      final key = (await tasks.list()).single.key;
      expect((await tasks.control('Pause', key)).isSuccess, isTrue);
      final result = await tasks.updateTrackers(key, [url, url, 'bad'], false);
      expect(result.isSuccess, isTrue, reason: result.message);
      expect(result.data!.summary, contains('新增 1，重复 1，无效 1'));
      expect(result.data!.rejected, isTrue);
      await restart();
      final detail = (await tasks.detail(key)).data!.snapshot;
      expect(detail.announceAfterComplete, isFalse);
      expect(detail.status, TaskStatus.paused);
      await checkTracker(key, url, present: true);
      expect(detail.connections, 0);
      expect((await tasks.updateTrackers(key, ['http://127.0.0.1:45550/b'], null)).data!.announce, isFalse);
      expect((await tasks.updateTrackers(key, [], true)).data!.announce, isTrue);
      final confirm = await tasks.updateTrackers(key, [url, 'http://127.0.0.1:45550/b'], null);
      expect(confirm.data!.summary, contains('新增 0，重复 2'));
      expect(confirm.data!.summary, contains('合计 2'));
    });

    test('显式填充文件不参与改选，未选文件在自动重名的根目录中恢复', () async {
      final file = await File(p.join(root.path, 'padded.torrent')).writeAsBytes([
        ...ascii.encode('d4:infod5:filesld6:lengthi3e4:pathl1:aeed4:attr1:p6:lengthi1eed6:lengthi4e4:pathl1:beee'),
        ...ascii.encode('4:name6:folder12:piece lengthi4e6:pieces40:'),
        ...sha1.convert([97, 98, 99, 0]).bytes,
        ...sha1.convert(ascii.encode('skip')).bytes,
        ...ascii.encode('ee'),
      ]);
      await Directory(p.join(output, 'folder')).create();
      final added = await tasks.addTorrent(file.path, null, output, [0]);
      expect(added.isSuccess, isTrue, reason: added.message);
      await file.delete();
      final item = (await tasks.list()).single;
      expect(item.name, 'folder（1）');
      final before = (await tasks.selection(item.key)).data!;
      expect(before.files.map((f) => f.fileIndex), [0, 2]);
      expect(before.files.map((f) => f.selected), [true, false]);
      expect((await tasks.selectFiles(before, {1})).isSuccess, isFalse);
      expect((await tasks.selectFiles(before, {2})).isSuccess, isTrue);
      await restart();
      final detail = (await tasks.detail(item.key)).data!;
      expect(detail.files.single.fileIndex, 2);
      expect(detail.files.single.fullPath, p.join(output, item.name, 'b'));
      expect(await File(p.join(output, item.name, 'a')).exists(), isTrue);
      expect(await Directory(p.join(output, 'folder')).list().isEmpty, isTrue);
    });

    for (final magnet in [false, true]) {
      test('${magnet ? '已绑定磁链' : '新导入种子'}改选后刷新并持久化当前映射，重启时即使错过通知也能核对', () async {
        final info = [
          ...ascii.encode('d5:filesld6:lengthi2e4:pathl1:aeed6:lengthi2e4:pathl1:beee'),
          ...ascii.encode('4:name4:pair12:piece lengthi4e6:pieces20:'),
          ...sha1.convert(ascii.encode('XYab')).bytes,
          ...ascii.encode('e'),
        ];
        final file = await File(p.join(root.path, 'pair.torrent'))
            .writeAsBytes([...ascii.encode('d4:info'), ...info, ...ascii.encode('e')]);
        final added = await tasks.addTorrent(file.path, null, output, null);
        expect(added.isSuccess, isTrue, reason: added.message);
        await file.delete();
        if (magnet) {
          final imported = (await tasks.list()).single;
          expect((await tasks.control('Purge', imported.key)).isSuccess, isTrue);
          final link = await tasks.addLink('magnet:?xt=urn:btih:${sha1.convert(info)}', output);
          expect(link.isSuccess, isTrue, reason: link.message);
        }
        final item = (await tasks.list()).single;
        final id = item.key.kernelId!;
        expect((await tasks.control('Pause', item.key)).isSuccess, isTrue);
        Future<JsonObject> inspect() => http.read('tasks/inspect', taskRef(id), (value) => value as JsonObject);
        final original = await inspect();
        final outputs = (original['display']['outputs'] as List).cast<String>();
        expect(outputs.map(p.basename), ['a', 'b']);
        final originalLayout = (await tasks.selection(item.key)).data!;
        expect(originalLayout.files.map((file) => file.name), ['a', 'b']);
        expect(originalLayout.files.map((file) => file.selected), [true, true]);
        expect((await tasks.selectFiles(originalLayout, {1})).isSuccess, isTrue);
        expect((await tasks.selectFiles(originalLayout, {0})).isSuccess, isFalse, reason: '版本已失效不能覆盖新选择');
        final refreshed = (await tasks.list()).single;
        expect(refreshed.key, item.key);
        expect(refreshed.status, TaskStatus.paused);
        expect(refreshed.totalSize, 2);
        for (final reopen in [false, true]) {
          if (reopen) await restart();
          final detail = (await tasks.detail(item.key)).data!;
          expect(detail.files.single.fileIndex, 1);
          expect(detail.files.single.fullPath, outputs.last);
          expect(detail.snapshot.totalSize, 2);
        }
        final saved = (await tasks.selection(item.key)).data!;
        expect(saved.files.map((file) => file.selected), [false, true]);
        expect(saved.revision, isNot(originalLayout.revision));
        expect((await tasks.selectFiles(saved, {0, 1})).isSuccess, isTrue);
        await restart();
        final restored = (await tasks.list()).single;
        expect(restored.status, TaskStatus.paused);
        expect(restored.totalSize, 4);
        expect((await tasks.detail(item.key)).data!.files.map((f) => f.fullPath), outputs);
        final latest = (await tasks.selection(item.key)).data!;
        expect((await tasks.selectFiles(latest, {1})).isSuccess, isTrue);
        expect((await tasks.control('Purge', item.key)).isSuccess, isTrue);
        for (final path in outputs) {
          expect(await File(path).exists(), isFalse);
        }
      });
    }

    test('相同 InfoHash 在同一目录复用暂停任务，更换下载目录只保留一个实例', () async {
      final original = await seed('one.torrent');
      final other = await seed('other.torrent');
      expect((await tasks.addTorrent(original.path, null, output, null)).isSuccess, isTrue);
      final id = (await tasks.list()).single.key;
      expect((await tasks.control('Pause', id)).isSuccess, isTrue);
      await restart();
      expect((await tasks.addTorrent(original.path, null, output, [0])).isSuccess, isTrue);
      final paused = (await tasks.list()).single;
      expect(paused.key.kernelId, id.kernelId);
      expect(paused.status, TaskStatus.paused);
      expect((await tasks.addTorrent(other.path, null, output, null)).isSuccess, isTrue);
      final duplicate = (await tasks.list()).single;
      expect(duplicate.key, id);
      expect(duplicate.status, TaskStatus.paused);
      expect(await File(p.join(output, 'a（1）.bin')).exists(), isFalse);
      final target = await downloadDirectory(p.join(root.path, 'other'));
      expect((await tasks.addTorrent(other.path, null, target, null)).isSuccess, isTrue);
      final moved = (await tasks.list()).single;
      expect(moved.key.kernelId, isNot(id.kernelId));
      expect(moved.savePath, target);
      expect(moved.name, 'a.bin');
      await restart();
      final restored = (await tasks.list()).single;
      expect(restored.key, moved.key);
      expect(restored.status, isNot(TaskStatus.error));
      expect((await tasks.control('Remove', restored.key)).isSuccess, isTrue);
      expect(await File(p.join(output, 'a.bin')).exists(), isTrue);
      expect(await original.exists(), isTrue);
    });

    test('ED2K 单文件占用时保留扩展名，重启和重加均沿用既有输出', () async {
      const ed = 'ed2k://|file|a.bin|1|BDE52CB31DE33E46245E05FBDBD6FB24|/';
      final taken = await File(p.join(output, 'a.bin')).writeAsString('keep');
      expect((await tasks.addLink(ed, output)).isSuccess, isTrue);
      final original = (await tasks.list()).single;
      expect(original.name, 'a（1）.bin');
      await restart();
      expect((await tasks.addLink(ed, output)).isSuccess, isTrue);
      expect((await tasks.list()).single.key.kernelId, original.key.kernelId);
      expect(await taken.readAsString(), 'keep');
    });

    test('ED2K 与磁链重复添加仍沿用内核实例、Tracker 重启后保留', () async {
      const ed = 'ED2K://|FILE|a|1|BDE52CB31DE33E46245E05FBDBD6FB24|/';
      const uri = 'magnet:?xt=urn:btih:387ac91166be0de3f6ab61abc032c9f12e3531c1';
      const urls = ['http://127.0.0.1:45550/announce'];
      Set<KernelId>? initial;
      for (final restartFirst in [false, true]) {
        if (restartFirst) await restart();
        await tasks.configure(shareRatio: 3, enabled: true, trackerUrls: urls, slots: 2);
        for (final link in [ed, uri]) {
          final added = await tasks.addLink(link, output);
          expect(added.isSuccess, isTrue, reason: added.message);
        }
        final current = await tasks.list();
        final ids = current.map((row) => row.key.kernelId!).toSet();
        expect(ids, hasLength(2));
        initial ??= ids;
        expect(ids, initial);
        await checkTracker(current.singleWhere((row) => row.magnetLink == uri).key, urls.single, present: true);
      }
      await restart();
      final rows = await tasks.list();
      expect(rows, hasLength(2));
      final magnet = rows.singleWhere((row) => row.magnetLink == uri);
      await checkTracker(magnet.key, urls.single, present: true);
      expect(rows.map((row) => row.key.kernelId).toSet(), initial);
    });
  }, skip: Platform.environment['DW_LIB_PATH'] == null);
}
