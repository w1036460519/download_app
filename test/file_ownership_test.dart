import 'dart:convert';
import 'dart:io';

import 'package:download_app/components/browser_file_deletion.dart';
import 'package:download_app/download_task.dart';
import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/file_ownership.dart';
import 'package:download_app/engine/models/task_file.dart';
import 'package:download_app/task_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  EngineHttp client(Object? Function(List<String>) check) {
    final http = EngineHttp(
      Uri.parse('http://127.0.0.1:1234/'),
      MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/tasks/owned');
        final body = jsonDecode(utf8.decode(request.bodyBytes));
        final flags = check(List<String>.from(body['paths']));
        return Response(jsonEncode({'code': 0, 'msg': '', 'data': flags}), 200);
      }),
    );
    addTearDown(http.close);
    return http;
  }

  test('按 256 个路径分批，归属结果按请求顺序一一匹配', () async {
    final batches = <int>[];
    final paths = List.generate(513, (i) => '/下载/$i');
    final service = client((batch) {
      batches.add(batch.length);
      return [for (final path in batch) path == batch.first];
    });
    expect(await readOwnedPaths(service, paths), {paths.first, paths[256], paths.last});
    expect(batches, [256, 256, 1]);
  });

  group('浏览器删除保护', () {
    late String root;
    late Directory temp;
    setUp(() async {
      temp = await Directory.systemTemp.createTemp('download-own-');
      root = await temp.resolveSymbolicLinks();
    });
    tearDown(() => temp.delete(recursive: true));

    Future<TaskFile> create(String name, {TaskKey? key, bool directory = false}) async {
      final path = p.join(root, name);
      if (directory) {
        await Directory(path).create(recursive: true);
      } else {
        await File(path).create(recursive: true);
      }
      return TaskFile(
        fileIndex: -1,
        name: p.basename(name),
        path: name,
        fullPath: path,
        totalSize: 0,
        resolvedParent: p.dirname(path),
        taskKey: key,
        isDirectory: directory,
      );
    }

    Future<List<String>> remove(List<TaskFile> files, FileOwnershipGuard guard, {bool mobile = false}) =>
        deleteBrowserFiles(
          root,
          files,
          resolvedRoot: root,
          permanent: files.map((f) => f.fullPath).toSet(),
          directChildrenOnly: mobile,
          guard: guard,
        );

    for (final mobile in [true, false]) {
      test('${mobile ? '移动端' : '桌面端'} 仅删除未认领路径并去重，内核归属优先于过期的列表', () async {
        const key = TaskKey(clientId: 'd', keyType: kKeyTypeBt, naturalKey: 'b', kernelId: (1, 3));
        final free = await create('free.txt');
        final parts = await create('.1-3.parts');
        final tagged = await create('old.mp4', key: key);
        final folder = await create('folder', directory: true);
        final failures = await remove([free, free, parts, tagged, folder], (paths, run) async {
          expect(paths, [free.fullPath, parts.fullPath, tagged.fullPath, folder.fullPath]);
          await run({parts.fullPath, folder.fullPath});
        }, mobile: mobile);
        expect(failures, hasLength(3));
        expect(await File(free.fullPath).exists(), isFalse);
        expect(await File(parts.fullPath).exists(), isTrue);
        expect(await File(tagged.fullPath).exists(), isTrue);
        expect(await Directory(folder.fullPath).exists(), isTrue);
      });
    }

    test('本地任务拥有的顶层目录保护未登记子项，也保护其父目录', () async {
      const key = TaskKey(clientId: 'd', keyType: kKeyTypeBt, naturalKey: 'e', kernelId: (1, 4));
      final task = DownloadTask(key: key, savePath: p.join(root, 'files'), rootName: 'root');
      TaskManager.instance.addTask(task);
      addTearDown(() => TaskManager.instance.removeTask(key));
      final parent = await create('files', directory: true);
      final child = await create(p.join('files', 'root', 'extra'));
      for (final item in [child, parent]) {
        expect(await remove([item], (_, run) => run({})), hasLength(1));
      }
      expect(await File(child.fullPath).exists(), isTrue);
    });

    test('服务断开和响应数量或类型不符时均不执行删除', () async {
      final file = await create('keep.txt');
      for (final bad in [
        [],
        [0],
        [false, false],
        null,
      ]) {
        final service = client((_) => bad);
        final failures = await remove([file], (paths, run) async {
          await run(await readOwnedPaths(service, paths));
        });
        expect(failures.single, contains('无法确认文件归属'));
        expect(await File(file.fullPath).exists(), isTrue);
      }
      final failures = await deleteBrowserFiles(root, [file], resolvedRoot: root, permanent: {file.fullPath});
      expect(failures.single, contains('无法确认文件归属'));
      expect(await File(file.fullPath).exists(), isTrue);
    });

    test('首批成功、尾批失败时整组保留', () async {
      final files = [for (var i = 0; i < 257; i++) await create('file$i')];
      final service = client((paths) => List.filled(paths.length == 256 ? 256 : 0, false));
      final failures = await remove(files, (paths, run) async {
        await run(await readOwnedPaths(service, paths));
      });
      expect(failures, hasLength(files.length));
      expect(await temp.list().length, files.length);
    });

    test('移动端拒绝目录外和嵌套路径，查询前消失的文件不进入删除队列', () async {
      final nested = await create(p.join('nested', 'one'));
      final missing = await create('missing');
      await File(missing.fullPath).delete();
      final failures = await remove([nested, missing], (_, run) async => fail('不应查询这些路径'), mobile: true);
      expect(failures.single, contains('位置已变更'));
      expect(await File(nested.fullPath).exists(), isTrue);
    });

    test('核对期间中间目录或目标被替换为链接，两种情况都不能执行删除', () async {
      final keep = await create('keep');
      final child = await create(p.join('dir', 'keep'));
      final old = await create('old');
      final failures = await remove([child, old], (_, run) async {
        await Directory(p.join(root, 'dir')).rename(p.join(root, 'renamed'));
        await Link(p.join(root, 'dir')).create(root);
        await File(old.fullPath).delete();
        await Link(old.fullPath).create(keep.fullPath);
        await run({});
      });
      expect(failures, hasLength(2));
      expect(await File(keep.fullPath).exists(), isTrue);
      expect(await Link(old.fullPath).exists(), isTrue);
    }, skip: Platform.isWindows);
  });
}
