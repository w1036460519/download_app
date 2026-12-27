import 'dart:convert';
import 'dart:io';

import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/kernel_files.dart';
import 'package:download_app/engine/kernel_tasks.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'gateway_fixture.dart';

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
  late bool summaries;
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
    summaries = false;
    cursor = 'initial';
    final transport = fixtureEngine(
      Uri.parse('http://127.0.0.1/'),
      protobufClient((request) async {
        final body = request.bodyBytes.isEmpty ? <String, dynamic>{} : requestParams(request);
        calls.add((request.url.path, body));
        http.Response ok(Object? data) =>
            http.Response.bytes(utf8.encode(jsonEncode({'code': 0, 'msg': '', 'data': data})), 200);
        switch (request.url.path) {
          case '/api/test/session':
            return ok({
              'slots': {'downloads': 2, 'uploads': 2},
              'sharing_enabled': true,
            });
          case '/api/test/tasks/changes':
            return ok({
              'cursor': cursor,
              'reset': reset || body.isEmpty,
              'task_ids': [for (final id in changed) taskRef(id)['task_id']],
              if (summaries)
                'summaries': [
                  for (final id in changed)
                    if (rows.containsKey(id)) Map.of(rows[id]!)..remove('display'),
                ],
              if (summaries)
                'removed': [
                  for (final id in changed)
                    if (!rows.containsKey(id)) taskRef(id)['task_id'],
                ],
            });
          case '/api/test/tasks/list':
            final ids = (body['task_ids'] as List?)?.map(kernelId);
            return ok(
              ids == null
                  ? rows.values.toList()
                  : [
                      for (final id in ids)
                        if (rows.containsKey(id)) rows[id],
                    ],
            );
          case '/api/test/tasks/inspect':
            final key = kernelId(body['task_id']);
            if (fail == key) return http.Response('', 503);
            if (missingData == key) return http.Response('{"code":0,"msg":""}', 200);
            return ok(rows[key]);
          case '/api/test/commands':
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

  test('事件批量更新列表摘要和删除项，详情由页面单独按 ID 请求', () async {
    summaries = true;
    final key = (await tasks.list()).single.key;
    calls.clear();
    rows[other] = record(other);
    changed = [id, other];
    final batch = await tasks.synchronize();
    expect(batch.items, hasLength(2));
    expect(batch.detail(key), isNull);
    expect(calls.map((e) => e.$1), ['/api/test/tasks/changes', '/api/test/tasks/list']);
    expect(calls.last.$2['task_ids'], [taskRef(other)['task_id']]);
    await tasks.detail(key);
    expect(calls.last.$1, '/api/test/tasks/inspect');
    expect(kernelId(calls.last.$2['task_id']), id);
    calls.clear();
    rows.remove(other);
    changed = [other];
    expect((await tasks.list()).single.key, key);
    expect(calls.single.$1, '/api/test/tasks/changes');
  });

  test('初次设置共用列表，仅对 P2P 任务应用策略，后续刷新只读变更游标', () async {
    rows[other] = record(other);
    rows[other]!['view']['task']['protocol'] = 'Http';
    await tasks.configure(shareRatio: 3, enabled: true, trackerUrls: [], slots: 2);
    expect(calls.map((c) => c.$1), [
      '/api/test/session',
      '/api/test/tasks/changes',
      '/api/test/tasks/list',
      '/api/test/commands',
    ]);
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
    expect(calls.single.$1, '/api/test/tasks/changes');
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
    expect(calls.map((c) => c.$1), ['/api/test/tasks/changes', '/api/test/tasks/inspect', '/api/test/tasks/inspect']);
    expect(calls.last.$2, taskRef(other));
    calls.clear();
    reset = true;
    rows.clear();
    expect(await tasks.list(), isEmpty);
    expect(calls.first.$2, {'cursor': 'next'});
    expect(calls.map((c) => c.$1), ['/api/test/tasks/changes', '/api/test/tasks/list']);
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
    expect(calls.map((c) => c.$1), isNot(contains('/api/test/commands')));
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
    expect(calls.single.$1, '/api/test/tasks/inspect');
    expect(detail.files.map((file) => file.fileIndex), [0, 4]);
    expect(detail.files.map((file) => file.totalDone), [1, 3]);
    row['display']['file_ids'] = [1, 1, 1];
    expect((await tasks.detail(task.key)).isSuccess, isFalse);
  });

  for (final protocol in ['Bt', 'Ed2k', 'Http']) {
    test('$protocol 详情和文件浏览的单文件进度口径一致，预分配不算完成', () async {
      final temp = await Directory.systemTemp.createTemp('kernel-file-progress-');
      addTearDown(() => temp.delete(recursive: true));
      final root = await temp.resolveSymbolicLinks();
      final path = p.join(root, 'file.bin');
      await File(path).writeAsBytes([1, 2, 3, 4]);
      row['view']['task'].addAll({'protocol': protocol, 'written': 4, 'verified': 2, 'recoverable': 1});
      row['display'].addAll({
        'path': root,
        'name': 'file.bin',
        'directory': false,
        if (protocol == 'Bt') ...{
          'outputs': [path],
          'lengths': [4],
          'file_ids': [0],
          'verified_bytes': [2],
        },
      });
      final task = (await tasks.list()).single;
      expect(task.totalDone, 4);
      final expected = protocol == 'Http' ? 4 : 2;
      expect((await tasks.detail(task.key)).data!.files.single.totalDone, expected);
      expect((await tasks.directory(root)).single.totalDone, expected);
      if (protocol == 'Bt') {
        row['display']['verified_bytes'] = [0];
        expect((await tasks.detail(task.key)).data!.files.single.totalDone, 0);
        row['display'].remove('verified_bytes');
        expect((await tasks.detail(task.key)).data!.files.single.totalDone, 2);
      }
    });

    test('$protocol 重启后从内核详情还原速度历史、峰值与完成时间', () async {
      row['view']['task'].addAll({'protocol': protocol, 'download': 'Completed', 'written': 4});
      row['view'].addAll({'download_rate': 0, 'upload_rate': 0, 'max_download_rate': 300, 'max_upload_rate': 20});
      row['metrics'] = {
        'total_download': 9,
        'total_done': 4,
        'completed_at_ms': 1700000000123,
        'max_download_rate': 300,
        'max_upload_rate': 20,
        'speed_history': [
          {'at_ms': 1700000000000, 'download': 250, 'upload': 10},
          {'at_ms': 1700000000123, 'download': 0, 'upload': 0},
        ],
      };
      final summary = (await tasks.list()).single;
      final key = summary.key;
      expect(summary.downloadRateHistory, isEmpty);
      expect(summary.maxDownloadRate, 300);
      expect(summary.maxUploadRate, 20);
      final detail = (await tasks.detail(key)).data!.snapshot;
      expect(detail.totalDone, 4);
      expect(detail.totalDownload, 9);
      expect(detail.completedAtMs, 1700000000123);
      expect(detail.maxDownloadRate, 300);
      expect(detail.downloadRateHistory, [250.0, 0.0]);
      expect(detail.uploadRateHistory, protocol == 'Http' ? isEmpty : equals([10.0, 0.0]));
      expect(detail.downloadRate, 0);
      changed = [id];
      final batch = await tasks.synchronize();
      expect(batch.detail(key)!.data!.snapshot.downloadRateHistory, detail.downloadRateHistory);
      expect(batch.items.single.maxDownloadRate, 300);
    });
  }

  test('HTTP 详情按分片绝对位置计算写入量，收到刷盘事件才显示完成，暂停和重启沿用断点', () async {
    row['view']['task'].addAll({'protocol': 'Http', 'size': 301, 'written': 160});
    row['pieces'] = [
      {'start': 0, 'end': 100, 'next': 10, 'written': 35},
      {'start': 100, 'end': 200, 'next': 175, 'written': 200},
      {'start': 200, 'end': 301, 'next': 225},
    ];
    final summary = (await tasks.list()).single;
    expect(summary.httpParts, isEmpty);
    final detail = (await tasks.detail(summary.key)).data!.snapshot;
    final parts = detail.httpParts;
    expect(detail.totalDone, 160);
    expect(parts.map((part) => part.downloaded), [35, 100, 25]);
    expect(parts.map((part) => part.synced), [10, 75, 25]);
    expect(parts.last.size, 101);
    expect(parts[1].awaitingSync, isTrue);
    expect(parts[1].completed, isFalse);

    changed = [id];
    row['pieces'][1]['next'] = 200;
    calls.clear();
    final batch = await tasks.synchronize();
    final synced = batch.detail(summary.key)!.data!.snapshot;
    expect(synced.httpParts[1].completed, isTrue);
    expect(synced.httpParts[1], isNot(parts[1]));
    expect(calls.map((c) => c.$1), ['/api/test/tasks/changes', '/api/test/tasks/inspect']);

    row['view']['task'].addAll({'download': 'Paused', 'written': 135});
    row['pieces'][0].remove('written');
    final restarted = KernelTasks(tasks.http, 'test');
    final restored = (await restarted.detail((await restarted.list()).single.key)).data!.snapshot;
    expect(restored.status, TaskStatus.paused);
    expect(restored.httpParts.map((part) => part.downloaded), [10, 100, 25]);
  });

  test('未提供或无效的 HTTP 分片不会导致详情读取失败，其他协议不读分片', () async {
    final active = {'start': 0, 'end': 4, 'next': 2, 'written': 3};
    row['pieces'] = [active];
    final bt = (await tasks.list()).single;
    expect((await tasks.detail(bt.key)).data!.snapshot.httpParts, isEmpty);
    row['view']['task']['protocol'] = 'Http';
    changed = [id];
    final key = (await tasks.list()).single.key;
    for (final pieces in [
      null,
      [],
      [
        active,
        {'start': 3, 'end': 5, 'next': 4},
      ],
      [active, 'unknown'],
      [
        {...active, 'next': 4},
      ],
      [
        {...active, 'written': 5},
      ],
      [
        {...active, 'written': '3'},
      ],
      [
        {...active, 'end': 0},
      ],
    ]) {
      row['pieces'] = pieces;
      expect((await tasks.detail(key)).data!.snapshot.httpParts, isEmpty);
    }
  });

  test('HTTP 详情直接展示内核历史和实时速率，首点和暂停均不丢失历史', () async {
    row['view']['task']['protocol'] = 'Http';
    row['metrics'] = {
      'speed_history': [
        {'at_ms': 1700000000000, 'download': 250, 'upload': 0},
      ],
    };
    final key = (await tasks.list()).single.key;
    expect((await tasks.detail(key)).data!.snapshot.downloadRateHistory, [250]);
    changed = [id];
    row['view']['task']['written'] = 3;
    row['view']['download_rate'] = 800;
    row['metrics']['speed_history'].add({'at_ms': 1700000000500, 'download': 800, 'upload': 0});
    final batch = await tasks.synchronize();
    final live = batch.detail(key)!.data!.snapshot;
    expect(live.downloadRate, 800);
    expect(batch.items.single.downloadRate, live.downloadRate);
    expect(live.downloadRateHistory, [250, 800]);
    expect(live.uploadRateHistory, isEmpty);
    expect((await tasks.detail(key)).data!.snapshot.downloadRateHistory, live.downloadRateHistory);
    row['view']['task']['paused'] = true;
    row['view']['download_rate'] = 0;
    row['metrics']['speed_history'].add({'at_ms': 1700000001000, 'download': 0, 'upload': 0});
    final paused = (await tasks.synchronize()).detail(key)!.data!.snapshot;
    expect(paused.downloadRate, 0);
    expect(paused.downloadRateHistory, [250, 800, 0]);
    expect(live.downloadRateHistory, [250, 800]);
  });

  test('重试时直接展示内核速率，正文流量不重复增加文件进度', () async {
    await tasks.list();
    changed = [id];
    row['session_body'] = {'download': 2};
    await tasks.list();
    row['session_body'] = {'download': 2048};
    row['view']['download_rate'] = 512;
    final retrying = (await tasks.list()).single;
    expect(retrying.totalDone, 0);
    expect(retrying.downloadRate, 512);
  });

  for (final protocol in ['Bt', 'Ed2k']) {
    test('$protocol 完成后分享只有上传速率，列表和详情使用同一份内核数据', () async {
      row['view']['task'].addAll({'protocol': protocol, 'download': 'Completed', 'share': 'Serving', 'uploaded': 10});
      row['view'].addAll({'download_rate': 0, 'upload_rate': 200, 'max_upload_rate': 300});
      final summary = (await tasks.list()).single;
      expect(summary.status, TaskStatus.completed);
      expect(summary.downloadRate, 0);
      expect(summary.uploadRate, 200);
      final detail = (await tasks.detail(summary.key)).data!.snapshot;
      expect(detail.uploadRate, summary.uploadRate);
      expect(detail.maxUploadRate, 300);
    });

    test('$protocol 区分真正排队、寻找资源和实际传输', () async {
      final task = row['view']['task'] as JsonObject;
      task['protocol'] = protocol;
      task['download'] = 'Queued';
      row['state'] = 'Queued';
      expect((await tasks.list()).single.status, TaskStatus.queued);
      changed = [id];
      row['state'] = 'Downloading';
      final searching = (await tasks.list()).single;
      expect(searching.status, TaskStatus.downloading);
      expect(searching.statusHint, '寻找资源');
      task['download'] = 'Active';
      final active = (await tasks.list()).single;
      expect(active.status, TaskStatus.downloading);
      expect(active.statusHint, isNull);
      task['download'] = 'Queued';
      task['paused'] = true;
      expect((await tasks.list()).single.status, TaskStatus.paused);
    });
  }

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

  test('空增量保留原速率，内核下发归零后保留峰值和文件进度', () async {
    final initial = (await tasks.list()).single;
    changed = [id];
    row['view']['task'].addAll({'written': 3, 'uploaded': 4});
    row['view'].addAll({'download_rate': 512, 'upload_rate': 32, 'max_upload_rate': 64});
    final running = (await tasks.list()).single;
    expect(running.downloadRate, 512);
    expect(running.uploadRate, 32);
    changed = [];
    calls.clear();
    expect((await tasks.list()).single, same(running));
    expect(calls.single.$1, '/api/test/tasks/changes');
    changed = [id];
    row['view'].addAll({'download_rate': 0, 'upload_rate': 0});
    final idle = (await tasks.list()).single;
    expect(idle.downloadRate, 0);
    expect(idle.uploadRate, 0);
    expect(idle.totalDone, 3);
    expect(idle.key, initial.key);
    expect(idle.maxUploadRate, 64);
    expect(running.downloadRate, 512);
  });

  test('最后一次进度后立即暂停或完成，下一次通知直接清零速率', () async {
    rows[other] = record(other);
    await tasks.list();
    changed = [id, other];
    for (final entry in rows.values) {
      entry['view']['task'].addAll({'written': 3, 'uploaded': 4});
      entry['view'].addAll({'download_rate': 128, 'upload_rate': 64});
    }
    expect((await tasks.list()).map((task) => task.downloadRate), everyElement(greaterThan(0)));
    for (final entry in rows.values) {
      entry['view'].addAll({'download_rate': 0, 'upload_rate': 0});
    }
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
