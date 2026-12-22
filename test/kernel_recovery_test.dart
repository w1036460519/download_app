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
  const id = (1, 1);
  const other = (1, 2);
  final root = Directory.systemTemp.absolute.path;
  late KernelTasks tasks;
  late JsonObject row;
  late Map<KernelId, JsonObject> rows;
  late List<KernelId> changed;
  late List<(String, JsonObject)> calls;
  late bool reset;
  late String cursor;
  KernelId? fail;
  KernelId? missingData;

  JsonObject record(KernelId key) => {
    ...taskRef(key),
    'display': {'name': 'sample', 'directory': true, 'path': root, 'created': 1, 'link': 'magnet:?xt=test'},
    'state': 'Running',
    'view': <String, dynamic>{
      'task': {
        'protocol': 'Bt',
        'download': 'Active',
        'size': 4,
        'written': 0,
        'uploaded': 0,
        'share': 'Available',
        'policy': 'Unlimited',
      },
    },
  };
  setUp(() {
    fail = missingData = null;
    row = record(id);
    rows = {id: row};
    changed = [];
    calls = [];
    reset = false;
    cursor = 'initial';
    final transport = EngineHttp(
      Uri.parse('http://127.0.0.1/'),
      MockClient((request) async {
        final body = request.body.isEmpty ? <String, dynamic>{} : jsonDecode(request.body) as JsonObject;
        calls.add((request.url.path, body));
        http.Response ok(Object? data) =>
            http.Response.bytes(utf8.encode(jsonEncode({'code': 0, 'msg': '', 'data': data})), 200);
        switch (request.url.path) {
          case '/v1/session':
            return ok({
              'slots': {'downloads': 2, 'uploads': 2},
              'sharing_enabled': true,
            });
          case '/v1/tasks/changes':
            return ok({
              'cursor': cursor,
              'reset': reset || body.isEmpty,
              'task_ids': [for (final id in changed) taskRef(id)['task_id']],
            });
          case '/v1/tasks/list':
            return ok(rows.values.toList());
          case '/v1/tasks/inspect':
            final key = kernelId(body['task_id']);
            if (fail == key) return http.Response('', 503);
            if (missingData == key) return http.Response('{"code":0,"msg":""}', 200);
            return ok(rows[key]);
          case '/v1/commands':
            return ok({
              'operation_id': [1, 1],
              'phase': {
                'Finished': {'Ok': 'Applied'},
              },
            });
          default:
            throw StateError('unexpected request');
        }
      }),
    );
    addTearDown(transport.close);
    tasks = KernelTasks(transport, 'test');
  });

  test('初次设置共用列表，仅对 P2P 任务应用策略，后续刷新只读变更游标', () async {
    rows[other] = record(other);
    rows[other]!['view']['task']['protocol'] = 'Http';
    await tasks.configure(shareRatio: 3, enabled: true, trackerUrls: [], slots: 2);
    expect(calls.map((c) => c.$1), ['/v1/session', '/v1/tasks/changes', '/v1/tasks/list', '/v1/commands']);
    expect(calls.last.$2, {
      'command': {
        'Policy': [
          [1, 1],
          {'Ratio': 3},
        ],
      },
    });
    calls.clear();
    expect(await tasks.list(), hasLength(2));
    expect(calls.single.$1, '/v1/tasks/changes');
    expect(calls.single.$2, {'cursor': 'initial'});
  });

  test('变更只读取涉及实例，去重后应用新增和删除，过期游标重新取全量', () async {
    expect((await tasks.list()).single.key.kernelId, id);
    expect(calls.first.$2, isEmpty);
    calls.clear();
    rows = {other: record(other)};
    changed = [id, id, other];
    cursor = 'next';
    expect((await tasks.list()).single.key.kernelId, other);
    expect(calls.map((c) => c.$1), ['/v1/tasks/changes', '/v1/tasks/inspect', '/v1/tasks/inspect']);
    expect(calls.last.$2, taskRef(other));
    calls.clear();
    reset = true;
    rows.clear();
    expect(await tasks.list(), isEmpty);
    expect(calls.first.$2, {'cursor': 'next'});
    expect(calls.map((c) => c.$1), ['/v1/tasks/changes', '/v1/tasks/list']);
  });

  test('一项已移除而另一项读取失败，不提交部分变更或推进游标', () async {
    rows[other] = record(other);
    await tasks.list();
    rows.remove(id);
    changed = [id, other];
    cursor = 'next';
    fail = other;
    await expectLater(tasks.list(), throwsA(isA<EngineRequestError>()));
    fail = null;
    calls.clear();
    changed = [];
    expect(await tasks.list(), hasLength(2));
    expect(calls.first.$2, {'cursor': 'initial'});
    changed = [id, other];
    expect((await tasks.list()).single.key.kernelId, other);
  });

  test('缺失 data 和实例不匹配都不等同于明确的空详情', () async {
    final key = (await tasks.list()).single.key;
    changed = [id];
    missingData = id;
    await expectLater(tasks.list(), throwsA(isA<EngineRequestError>()));
    missingData = null;
    rows[id] = record(other);
    await expectLater(tasks.list(), throwsA(isA<EngineRequestError>()));
    expect((await tasks.detail(key)).isSuccess, isFalse);
    rows.clear();
    expect((await tasks.detail(key)).message, '任务已移除');
    expect(await tasks.list(), isEmpty);
  });

  for (final protocol in ['Http', 'Bt', 'Ed2k']) {
    test('$protocol 失败恢复只提交 Resume，保留上层暂停', () async {
      row['state'] = 'Failed';
      row['view']['task']['protocol'] = protocol;
      final task = (await tasks.list()).single;
      expect(task.status, TaskStatus.error);
      calls.clear();
      expect((await tasks.control('Resume', task.key)).isSuccess, isTrue);
      expect(calls.single.$2, {
        'command': {
          'Resume': {
            'Task': [1, 1],
          },
        },
      });
      changed = [id];
      row['state'] = 'Running';
      row['view']['protocol_paused'] = true;
      expect((await tasks.list()).single.status, TaskStatus.paused);
    });
  }

  test('存储未复核的任务保留移除能力，不在启动时覆盖其策略', () async {
    row['view']['recovery_blocked'] = true;
    await tasks.configure(shareRatio: 3, enabled: true, trackerUrls: [], slots: 2);
    final task = (await tasks.list()).single;
    expect(task.status, TaskStatus.error);
    expect(task.failureKind, 'recovery_blocked');
    expect(task.lastError, contains('继续'));
    expect(task.lastError, contains('重启'));
    expect(calls.map((c) => c.$1), isNot(contains('/v1/commands')));
    expect((await tasks.control('Remove', task.key)).isSuccess, isTrue);
    expect(calls.last.$2, {
      'command': {
        'Remove': [1, 1],
      },
    });
  });

  test('做种失败后保留进度，单条详情使用绝对路径、原始编号和选中状态', () async {
    row['state'] = 'Failed';
    row['view']['task'].addAll({'download': 'Completed', 'written': 4});
    row['display'].addAll({
      'outputs': [p.join(root, 'sample', 'a'), null, p.join(root, 'sample', 'b')],
      'lengths': [1, 8, 3],
      'file_ids': [0, 2, 4],
    });
    final task = (await tasks.list()).single;
    expect(task.failureKind, 'sharing');
    expect(task.progress, 1);
    calls.clear();
    final detail = (await tasks.detail(task.key)).data!;
    expect(calls.single.$1, '/v1/tasks/inspect');
    expect(detail.files.map((file) => file.fileIndex), [0, 4]);
    expect(detail.files.map((file) => file.totalDone), [1, 3]);
    row['display']['file_ids'] = [1, 1, 1];
    expect((await tasks.detail(task.key)).isSuccess, isFalse);
  });

  test('等待重试和离线不误作失败，HTTP 终止失败保留状态码', () async {
    row['view']['task']['protocol'] = 'Http';
    row.addAll({'failure_kind': 'http_status', 'http_status': 503});
    changed = [id];
    for (final entry in {'Waiting': '等待重试', 'Offline': '等待联网', 'Blocked': '等待资源'}.entries) {
      row['state'] = entry.key;
      final task = (await tasks.list()).single;
      expect(task.status, TaskStatus.queued);
      expect(task.statusHint, entry.value);
      expect(task.failureKind, isNull);
    }
    row['state'] = 'Failed';
    final failed = (await tasks.list()).single;
    expect(failed.status, TaskStatus.error);
    expect(failed.failureKind, 'http_status');
    expect(failed.httpStatus, 503);
  });

  test('其他实例变更不触发本任务采样，本任务计数停止则归零', () async {
    final initial = (await tasks.list()).single;
    changed = [id];
    row['view']['task'].addAll({'written': 3, 'uploaded': 4});
    await Future<void>.delayed(const Duration(milliseconds: 510));
    final running = (await tasks.list()).single;
    expect(running.downloadRate, greaterThan(0));
    expect(running.uploadRate, greaterThan(0));
    changed = [];
    calls.clear();
    await Future<void>.delayed(const Duration(milliseconds: 510));
    expect((await tasks.list()).single, same(running));
    expect(calls.single.$1, '/v1/tasks/changes');
    changed = [id];
    final idle = (await tasks.list()).single;
    expect(idle.downloadRate, 0);
    expect(idle.uploadRate, 0);
    expect(idle.totalDone, 3);
    expect(idle.key, initial.key);
    expect(idle.maxUploadRate, running.maxUploadRate);
    expect(running.downloadRate, greaterThan(0));
  });

  test('最后一次进度后立即暂停或完成，下一次通知直接清零速率', () async {
    rows[other] = record(other);
    await tasks.list();
    changed = [id, other];
    for (final entry in rows.values) {
      entry['view']['task'].addAll({'written': 3, 'uploaded': 4});
    }
    await Future<void>.delayed(const Duration(milliseconds: 510));
    expect((await tasks.list()).map((task) => task.downloadRate), everyElement(greaterThan(0)));
    row['view']['task']['paused'] = true;
    rows[other]!['view']['task']['download'] = 'Completed';
    final stopped = await tasks.list();
    expect(stopped.map((task) => task.status), unorderedEquals([TaskStatus.paused, TaskStatus.completed]));
    for (final task in stopped) {
      expect(task.downloadRate, 0);
      expect(task.uploadRate, 0);
      expect((await tasks.detail(task.key)).data!.snapshot.downloadRate, 0);
    }
  });

  test('暂停不覆盖已完成任务的停止和分享达标原因', () async {
    row['view']['global_paused'] = true;
    row['view']['task']['download'] = 'Completed';
    changed = [id];
    for (final state in ['Serving', 'Available', 'Waiting', 'Stopped', 'TargetReached']) {
      row['view']['task']['share'] = state;
      final task = (await tasks.list()).single;
      expect(task.status, TaskStatus.completed);
      expect(task.share, ['Stopped', 'TargetReached'].contains(state) ? state : 'Paused');
    }
  });
}
