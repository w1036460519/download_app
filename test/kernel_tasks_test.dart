import 'dart:convert';
import 'dart:io';

import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/kernel_files.dart';
import 'package:download_app/engine/kernel_tasks.dart';
import 'package:download_app/engine/models/task_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

void main() {
  test('Windows 驱动器与 UNC 扩展路径匹配保存根，跨卷和父目录穿越被拒绝', () {
    final windows = p.Context(style: p.Style.windows);
    expect(relativeOutput(r'C:\save', r'\\?\C:\save\dir\a', context: windows), r'dir\a');
    expect(relativeOutput(r'\\host\share\save', r'\\?\UNC\host\share\save\a', context: windows), 'a');
    for (final path in [r'\\?\D:\save\a', r'C:\save\..\a', r'\\?\C:\save2\a']) {
      expect(() => relativeOutput(r'C:\save', path, context: windows), throwsFormatException);
    }
  });

  test('拒绝文件名越界和重复路径', () {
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
      'file_id': 0,
      'path': ['a', 'b'],
      'length': 1,
    };
    expect(
      () => torrentFiles({
        'files': [
          file,
          {...file, 'file_id': 2},
        ],
      }),
      throwsFormatException,
    );
  });

  late Directory root;
  late KernelTasks tasks;
  final calls = <(String, JsonObject)>[];
  const id = (9223198576938368073, 1);
  const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, kernelId: id, naturalKey: 'link');
  var fail = false;

  setUp(() async {
    calls.clear();
    fail = false;
    root = await Directory.systemTemp.createTemp('kernel-layout-');
    final client = EngineHttp(
      Uri.parse('http://127.0.0.1/'),
      MockClient((request) async {
        http.Response ok(Object? data) =>
            http.Response.bytes(utf8.encode(jsonEncode({'code': 0, 'msg': '', 'data': data})), 200);
        calls.add((request.url.path, request.body.isEmpty ? {} : jsonDecode(request.body) as JsonObject));
        if (fail) return http.Response('', 503);
        return switch (request.url.path) {
          '/v1/session' => ok({
            'slots': {'downloads': 2, 'uploads': 2},
            'sharing_enabled': true,
          }),
          '/v1/tasks/changes' => ok({'cursor': '1', 'reset': true, 'task_ids': []}),
          '/v1/tasks/list' => ok([]),
          '/v1/bt/preview' => ok({
            'fingerprint': 'seed',
            'files': [
              {
                'file_id': 0,
                'path': ['root', 'a'],
                'length': 1,
              },
              {
                'file_id': 2,
                'path': ['root', 'b'],
                'length': 2,
              },
            ],
          }),
          '/v1/tasks/add' => ok(taskRef(id)),
          '/v1/commands' => ok({
            'operation_id': [1, 1],
            'phase': {
              'Finished': {'Ok': 'Applied'},
            },
          }),
          _ => throw StateError('Unexpected request'),
        };
      }),
    );
    addTearDown(client.close);
    tasks = KernelTasks(client, 'test');
  });
  tearDown(() async => root.delete(recursive: true));

  test('链接和设置只提交一次，协议解析与启动由内核负责', () async {
    const trackers = ['https://tracker.example.org/announce'];
    await tasks.configure(shareRatio: 3, enabled: true, trackerUrls: trackers, slots: 2);
    expect(calls.map((c) => c.$1), ['/v1/session', '/v1/tasks/changes', '/v1/tasks/list']);
    calls.clear();
    for (final link in [
      'http://example.org/a%20b',
      'https://example.org/文 件?a=  x  &sig=%2B+%3D%26',
      'magnet:?xt=urn:btih:hash&dn= 字  幕 &tr=http://example.org/announce',
      'ed2k://|file|demo|4|hash|/',
      Uri.encodeComponent('magnet:?xt=urn:btih:hash'),
    ]) {
      expect((await tasks.addLink(link, root.path)).isSuccess, isTrue);
      expect(calls.single.$1, '/v1/tasks/add');
      expect(calls.single.$2, {
        'link': link,
        'directory': await root.resolveSymbolicLinks(),
        'share_ratio': 3,
        'trackers': trackers,
      });
      calls.clear();
    }
    expect(await root.list().toList(), isEmpty);
  });

  test('命令只带内核实例，失败不重发也不推断任务状态', () async {
    for (final action in ['Pause', 'Resume', 'Remove', 'Purge']) {
      expect((await tasks.control(action, key)).isSuccess, isTrue);
      final wire = taskRef(id)['task_id'];
      expect(calls.single.$1, '/v1/commands');
      expect(calls.single.$2, {
        'command': {
          action: action == 'Pause' || action == 'Resume' ? {'Task': wire} : wire,
        },
      });
      calls.clear();
    }
    fail = true;
    expect((await tasks.addLink('http://example.org', root.path)).isSuccess, isFalse);
    expect((await tasks.control('Remove', key)).isSuccess, isFalse);
    expect(calls.map((c) => c.$1), ['/v1/tasks/add', '/v1/commands']);
    expect(await root.list().toList(), isEmpty);
  });

  test('预览确认后只提交指纹和原始文件编号，不再读取或保存原件', () async {
    final path = p.join(root.path, 'moved.torrent');
    final preview = await tasks.preview(path);
    expect(preview.files.map((file) => file.fileIndex), [0, 2]);
    await expectLater(tasks.addTorrent(path, preview, root.path, [1]), throwsFormatException);
    final result = await tasks.addTorrent(path, preview, root.path, [2]);
    expect(result.isSuccess, isTrue);
    expect(calls.map((c) => c.$1), ['/v1/bt/preview', '/v1/tasks/add']);
    expect(calls.last.$2, {
      'source': {
        'kind': 'imported_torrent',
        'request': hasLength(64),
        'fingerprint': 'seed',
        'directory': await root.resolveSymbolicLinks(),
        'name': 'root',
        'selected': [2],
      },
      'share_ratio': 0,
    });
    expect(await root.list().toList(), isEmpty);
  });
}
