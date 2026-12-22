import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/bt_task_controls.dart';
import 'package:download_app/components/file_list_row.dart';
import 'package:download_app/engine/bt_tasks.dart';
import 'package:download_app/engine/download_engine_binding.dart';
import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/kernel_tasks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _key = TaskKey(clientId: 'test', keyType: kKeyTypeBt, naturalKey: 'test', kernelId: (1, 2));

void main() {
  final calls = <(String, JsonObject)>[];
  late KernelTasks tasks;
  JsonObject file(int index) => {
    'file_id': index,
    'path': ['x', '$index.bin'],
    'length': 5,
    'selected': index == 3,
  };
  const tracker = {
    'index': 1,
    'swarm': 'V2',
    'state': 'available',
    'in_flight': false,
    'requests': 3,
    'successes': 2,
    'failures': 1,
    'timeouts': 1,
    'consecutive_failures': 0,
    'peers': 4,
    'peers_received': 12,
    'peers_accepted': 8,
    'elapsed_ms': 25,
    'traffic': {'received': 1536, 'sent': 42},
  };
  setUp(() {
    calls.clear();
    final client = EngineHttp(
      Uri.parse('http://127.0.0.1/'),
      MockClient((request) async {
        final path = request.url.path;
        final body = jsonDecode(request.body) as JsonObject;
        calls.add((path, body));
        final data = switch (path) {
          '/v1/bt/selection' => {
            'task_id': [1, 2],
            'layout_revision': [1, 8],
            'files': [file(0), file(3)],
          },
          '/v1/bt/selection/update' => null,
          '/v1/bt/trackers' => [tracker],
          '/v1/bt/trackers/update' => {
            'added': 1,
            'duplicated': 0,
            'invalid': 0,
            'blocked': 0,
            'exceeded': 0,
            'total': 2,
            'announce_after_complete': body['announce_after_complete'] ?? false,
          },
          _ => throw StateError('unexpected request $path'),
        };
        return http.Response.bytes(utf8.encode(jsonEncode({'code': 0, 'msg': '', 'data': data})), 200);
      }),
    );
    tasks = KernelTasks(client, 'test');
    addTearDown(client.close);
  });

  test('文件选择沿用非连续原始 ID，不能清空、选填充文件或跨会话提交', () async {
    final original = (await tasks.selection(_key)).data!;
    expect(original.files.map((f) => f.fileIndex), [0, 3]);
    expect((await tasks.selectFiles(original, {})).isSuccess, isFalse);
    expect((await tasks.selectFiles(original, {0, 1, 3})).isSuccess, isFalse);
    final other = KernelTasks(tasks.http, 'other');
    await expectLater(other.selectFiles(original, {3}), throwsFormatException);
    expect(calls, hasLength(1));
    expect((await tasks.selectFiles(original, {3, 0})).isSuccess, isTrue);
    expect(calls.last.$1, '/v1/bt/selection/update');
    expect(calls.last.$2, {
      'task_id': [1, 2],
      'expected': [1, 8],
      'selected': [0, 3],
    });
  });

  testWidgets('改选保留原勾选，空选择禁止保存，旧版本失败不重试或错误关闭', (tester) async {
    final reply = Completer<DwResult<void>>();
    var submissions = 0;
    await tester.pumpWidget(
      CupertinoApp(
        home: BtSelectionDialog(
          task: _key,
          load: tasks.selection,
          save: (layout, ids) {
            submissions++;
            expect(ids, {0});
            expect(layout.revision, (1, 8));
            return reply.future;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已选 1 / 2 项'), findsOneWidget);
    final button = find.ancestor(of: find.text('保存选择'), matching: find.byType(CupertinoButton));
    expect(tester.widget<CupertinoButton>(button).onPressed, isNull);
    await tester.tap(find.byType(FileListRow).last);
    await tester.pumpAndSettle();
    expect(find.text('已选 0 / 2 项'), findsOneWidget);
    expect(tester.widget<CupertinoButton>(button).onPressed, isNull);
    await tester.tap(find.byType(FileListRow).first);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pump();
    expect(submissions, 1);
    reply.complete(const DwResult(code: 5, message: '布局已变化'));
    await tester.pumpAndSettle();
    expect(find.textContaining('布局已变化'), findsOneWidget);
    expect(submissions, 1);
    expect(calls, hasLength(1));
  });

  testWidgets('Tracker 统计按需读取一次，通告策略与地址可以分别提交', (tester) async {
    await tester.binding.setSurfaceSize(const Size(380, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CupertinoApp(
        home: BtTrackerDialog(task: _key, announce: true, load: tasks.trackers, save: tasks.updateTrackers),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('#1 · V2 · 可用 · 25 ms'), findsOneWidget);
    expect(find.text('接收 1.5 KB · 发送 42 B'), findsOneWidget);
    expect(find.textContaining('累计接纳 8 / 12'), findsOneWidget);
    expect(calls, hasLength(1));
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存更改'));
    await tester.pumpAndSettle();
    expect(calls.last.$2, {
      'task_id': [1, 2],
      'announce_after_complete': false,
    });
    await tester.enterText(find.byType(CupertinoTextField), '  http://example.org/a  \r\n\n https://example.org/b  ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存更改'));
    await tester.pumpAndSettle();
    expect(calls.last.$2, {
      'task_id': [1, 2],
      'urls': ['http://example.org/a', 'https://example.org/b'],
    });
    expect(find.textContaining('合计 2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
    expect(calls, hasLength(3));
  });
}
