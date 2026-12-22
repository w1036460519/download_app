import 'dart:convert';
import 'dart:io';

import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/kernel_files.dart';
import 'package:download_app/engine/kernel_tasks.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late KernelFiles files;
  late String output;
  const id = (9223198576938368073, 1);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('kernel-layout-');
    await Directory(p.join(root.path, 'kernel-trial')).create();
    files = KernelFiles(root.path, 'test-client');
    await files.initialize();
    output = await downloadDirectory(p.join(root.path, 'downloads'));
  });
  tearDown(() async => root.delete(recursive: true));

  test('磁链绑定时避开重名目录，按原序保存完整映射，重启只恢复已绑定来源', () async {
    const link = 'magnet:?xt=urn:btih:0000000000000000000000000000000000000000';
    await File(p.join(output, 'a', 'old')).create(recursive: true);
    await files.write(id, {
      'path': output,
      'link': link,
      'name': '磁力链接',
      'source': {'kind': 'public_magnet', 'uri': link, 'directory': output},
    });
    final row = {
      ...taskRef(id),
      'view': {
        'task': {'protocol': 'Bt', 'paused': false, 'download': 'Active', 'size': 0, 'written': 0, 'uploaded': 0},
      },
    };
    var state = 'AwaitingLayout';
    final bindings = <JsonObject>[], restores = <JsonObject>[];
    final client = EngineHttp(
      Uri.parse('http://127.0.0.1/'),
      MockClient((request) async {
        http.Response ok(Object? data) =>
            http.Response.bytes(utf8.encode(jsonEncode({'code': 0, 'msg': '', 'data': data})), 200);
        switch (request.url.path) {
          case '/v1/tasks':
            return ok([row]);
          case '/v1/tasks/detail':
            return ok({...row, 'state': state});
          case '/v1/bt/files':
            return ok({
              'files': [
                {
                  'path': ['a', 'b', '2.bin'],
                  'length': 2,
                },
                {
                  'path': ['a', '1.bin'],
                  'length': 1,
                },
              ],
            });
          case '/v1/bt/bind':
            bindings.add(jsonDecode(request.body) as JsonObject);
            state = 'Running';
            return ok(null);
          case '/v1/tasks/restore':
            restores.add(jsonDecode(request.body) as JsonObject);
            state = 'Running';
            return ok(taskRef(id));
          default:
            throw StateError('unexpected request');
        }
      }),
    );
    addTearDown(client.close);
    final tasks = KernelTasks(client, 'test-client', files);
    await tasks.initialize();
    final before = (await tasks.list()).single;
    expect(before.status, TaskStatus.resolving);
    final after = (await tasks.list()).single;
    expect(after.key, before.key);
    expect(after.name, 'a (1)');
    expect(after.isDirectory, isTrue);
    expect(bindings.single, {
      ...taskRef(id),
      'torrent_path': files.archive(id),
      'outputs': [p.join(output, 'a (1)', 'b', '2.bin'), p.join(output, 'a (1)', '1.bin')],
    });
    state = 'AwaitingSource';
    final next = KernelTasks(client, 'test-client', files);
    await next.initialize();
    expect(restores.single['task_id'], [id.$1, id.$2]);
    expect(restores.single['source']['kind'], 'bound_magnet');
    expect(restores.single['source']['outputs'], bindings.single['outputs']);
    expect(restores.single['source']['uri'], link);
    final detail = (await next.detail(after.key)).data!;
    expect(detail.files.map((f) => f.totalSize), [2, 1]);
    expect(detail.files.every((f) => f.totalDone == null), isTrue);
    expect(await File(p.join(output, 'a', 'old')).exists(), isTrue);
  });

  test('拒绝文件名越界、重复路径和 ED2K 编码分隔符', () {
    for (final part in ['..', '.', 'a/b', r'a\b', 'C:', '']) {
      expect(
        () => torrentFiles({
          'files': [
            {
              'path': ['a', part],
              'length': 1,
            },
          ],
        }),
        throwsFormatException,
      );
    }
    final file = {
      'path': ['a', 'b'],
      'length': 1,
    };
    expect(
      () => torrentFiles({
        'files': [file, file],
      }),
      throwsFormatException,
    );
    expect(() => linkFileName('ed2k://|file|..%2Foutside|1|hash|/', ed2k: true), throwsFormatException);
    expect(displayName('../bad'), isNot(contains('/')));
  });

  test('来源记录必须匹配任务实例，删除时仅移除自己的记录及归档', () async {
    final other = (id.$1, 2);
    for (final key in [id, other]) {
      await files.write(key, {
        'source': {'kind': 'http'},
      });
      await File(files.archive(key)).create();
    }
    await files.remove(id);
    expect(await files.read(id), isNull);
    expect(await File(files.archive(id)).exists(), isFalse);
    expect(await files.read(other), isNotNull);
    expect(await File(files.archive(other)).exists(), isTrue);
    final record = File(p.setExtension(files.archive(other), '.json'));
    await record.writeAsString(jsonEncode({...taskRef(id), 'source': {}}));
    await expectLater(files.read(other), throwsFormatException);
  });
}
