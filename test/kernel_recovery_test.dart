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
  const id = (301, 8);
  const clientId = 'retry';
  late Directory temp;
  late KernelFiles files;
  late KernelTasks tasks;
  late JsonObject row;
  late String state;
  late JsonObject source;
  late EngineHttp client;
  late List<String> calls;
  late List<JsonObject> commands;
  late List<JsonObject> restores;
  late JsonObject restoreReply;
  late int restoreCode;
  late String stateAfterRestore;
  late bool bindingLost;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('kernel-retry-');
    await Directory(p.join(temp.path, 'kernel-trial')).create();
    files = KernelFiles(temp.path, clientId);
    await files.initialize();
    calls = [];
    commands = [];
    restores = [];
    restoreReply = taskRef(id);
    restoreCode = 0;
    stateAfterRestore = 'Paused';
    state = 'Failed';
    bindingLost = false;
    row = {
      ...taskRef(id),
      'view': {
        'global_paused': true,
        'protocol_paused': true,
        'task': {'protocol': 'Bt', 'paused': false, 'download': 'Queued', 'size': 4, 'written': 0, 'uploaded': 0},
      },
    };
    source = {
      'kind': 'torrent',
      'torrent_path': files.archive(id),
      'outputs': [null, p.join(temp.path, 'b')],
    };
    client = EngineHttp(
      Uri.parse('http://127.0.0.1/'),
      MockClient((request) async {
        final path = request.url.path;
        calls.add(path);
        final body = request.body.isEmpty ? <String, dynamic>{} : jsonDecode(request.body) as JsonObject;
        http.Response reply(Object? data, {int code = 0}) =>
            http.Response.bytes(utf8.encode(jsonEncode({'code': code, 'msg': 'test', 'data': data})), 200);
        switch (path) {
          case '/v1/tasks':
            return reply([row]);
          case '/v1/tasks/detail':
            return reply({...row, 'state': state});
          case '/v1/tasks/restore':
            restores.add(body);
            if (restoreCode == 0) state = stateAfterRestore;
            return reply(restoreReply, code: restoreCode);
          case '/v1/tasks/retry-http':
            return reply(null);
          case '/v1/commands':
            commands.add(body['command']);
            return reply({
              'operation_id': [1, 2],
              'phase': {
                'Finished': {'Ok': null},
              },
            });
          case '/v1/bt/files':
            expect(body['uri'], source['uri']);
            if (bindingLost) {
              expect(body['directory'], temp.path);
              expect(body['torrent_path'], files.archive(id));
            }
            return reply({
              if (bindingLost) 'outputs': [null, p.join(temp.path, 'x (3)', 'b')],
              'files': [
                {
                  'file_id': 0,
                  'path': ['x', 'a'],
                  'length': 2,
                  'selected': false,
                },
                {
                  'file_id': 2,
                  'path': ['x', 'b'],
                  'length': 2,
                  'selected': true,
                },
              ],
            });
          case '/v1/bt/bind':
            // 请求已提交但宿主没有收到成功响应。
            bindingLost = true;
            state = 'Downloading';
            row['view']['task']['selected_size'] = 2;
            throw http.ClientException('response lost');
          default:
            throw StateError('unexpected $path');
        }
      }),
    );
    tasks = KernelTasks(client, clientId, files);
  });
  tearDown(() async {
    client.close();
    await temp.delete(recursive: true);
  });

  Future<void> initialize() async {
    await files.write(id, {'source': source, 'path': temp.path, 'link': 'original', 'name': 'x'});
    await tasks.initialize();
  }

  for (final protocol in ['Bt', 'Ed2k']) {
    test('$protocol 仅在手动重试时恢复完整来源，保留上层暂停', () async {
      row['view']['task']['protocol'] = protocol;
      if (protocol == 'Ed2k') {
        source = {'kind': 'ed2k', 'link': 'ed2k://|file|b|4|hash|/', 'output': p.join(temp.path, 'b')};
      }
      await initialize();
      final task = (await tasks.list()).single;
      expect(task.status, TaskStatus.error);
      expect(restores, isEmpty);
      expect((await tasks.control('Resume', task.key)).isSuccess, isTrue);
      expect(restores.single, {...taskRef(id), 'source': source});
      expect(commands.single, {
        'Resume': {'Task': taskRef(id)['task_id']},
      });
      final paused = (await tasks.list()).single;
      expect(paused.status, TaskStatus.paused);
      expect((await tasks.control('Resume', paused.key)).isSuccess, isTrue);
      expect(restores, hasLength(1));
    });
  }

  test('做种失败时列表保留继续入口和已完成文件进度，无需逐条查询详情', () async {
    row['state'] = 'Failed';
    row['view']['task'].addAll({'download': 'Completed', 'written': 4, 'share': 'Available'});
    source['outputs'] = [p.join(temp.path, 'a'), p.join(temp.path, 'b')];
    await files.write(id, {
      'source': source,
      'path': temp.path,
      'name': 'x',
      'lengths': [1, 3],
      'file_ids': [0, 1],
    });
    await tasks.initialize();
    calls.clear();
    final task = (await tasks.list()).single;
    expect(calls, ['/v1/tasks']);
    expect(task.status.canResume, isTrue);
    expect(task.failureKind, 'sharing');
    expect(task.progress, 1);
    final detail = (await tasks.detail(task.key)).data!;
    expect(detail.snapshot.failureKind, task.failureKind);
    expect(detail.files.map((file) => file.totalDone), [1, 3]);
    stateAfterRestore = 'Seeding';
    expect((await tasks.control('Resume', task.key)).isSuccess, isTrue);
    row.remove('state');
    expect((await tasks.list()).single.status, TaskStatus.completed);
    expect(restores, hasLength(1));
  });

  test('来源拒绝、任务号不符、驱动重启即失败都不解除暂停', () async {
    await initialize();
    final key = (await tasks.list()).single.key;
    restoreCode = 7;
    expect((await tasks.control('Resume', key)).code, 7);
    restoreCode = 0;
    restoreReply = taskRef((id.$1, 9));
    expect((await tasks.control('Resume', key)).isSuccess, isFalse);
    state = stateAfterRestore = 'Failed';
    restoreReply = taskRef(id);
    expect((await tasks.control('Resume', key)).isSuccess, isFalse);
    expect(commands, isEmpty);
    expect(restores, hasLength(3));
  });

  test('未复核任务只读展示，禁止恢复，仍可单独移除', () async {
    row['view']['recovery_blocked'] = true;
    state = 'AwaitingSource';
    await initialize();
    final task = (await tasks.list()).single;
    expect(task.status, TaskStatus.error);
    expect(task.failureKind, 'recovery_blocked');
    expect(task.lastError, contains('重启'));
    expect(calls, ['/v1/tasks', '/v1/tasks']);
    expect((await tasks.control('Resume', task.key)).isSuccess, isFalse);
    expect(restores, isEmpty);
    expect(commands, isEmpty);
    expect((await tasks.control('Remove', task.key)).isSuccess, isTrue);
    expect(commands.single, {'Remove': taskRef(id)['task_id']});
  });

  test('HTTP 仍使用专用重试入口', () async {
    row['view']['task']['protocol'] = 'Http';
    source = {'kind': 'http', 'url': 'https://example.invalid'};
    await initialize();
    final key = (await tasks.list()).single.key;
    expect((await tasks.control('Resume', key)).isSuccess, isTrue);
    expect(calls.last, '/v1/tasks/retry-http');
    expect(restores, isEmpty);
    expect(commands, isEmpty);
  });

  test('绑定响应丢失时只复查一次，沿用真实选项、路径及不连续文件编号', () async {
    row['view']['global_paused'] = false;
    row['view']['protocol_paused'] = false;
    state = 'AwaitingLayout';
    source = {'kind': 'public_magnet', 'uri': 'original&tr=extra', 'directory': temp.path};
    await initialize();
    final task = (await tasks.list()).single;
    final record = (await files.read(id))!;
    expect(record['name'], 'x (3)');
    expect(record['source']['kind'], 'bound_magnet');
    expect(record['source']['outputs'], [null, p.join(temp.path, 'x (3)', 'b')]);
    expect(record['file_ids'], [0, 2]);
    final detail = (await tasks.detail(task.key)).data!;
    expect(detail.files.single.fileIndex, 2);
    expect(calls.where((v) => v == '/v1/bt/bind'), hasLength(1));
    expect(calls.where((v) => v == '/v1/bt/files'), hasLength(2));
    expect(restores, isEmpty);
  });
}
