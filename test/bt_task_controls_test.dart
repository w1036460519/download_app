import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/bt_task_controls.dart';
import 'package:download_app/components/file_list_row.dart';
import 'package:download_app/engine/bt_tasks.dart';
import 'package:download_app/engine/download_engine_binding.dart';
import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/kernel_tasks.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'gateway_fixture.dart';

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
  setUp(() {
    calls.clear();
    final client = fixtureEngine(
      Uri.parse('http://127.0.0.1/'),
      protobufClient((request) async {
        final path = request.url.path;
        final body = requestParams(request);
        calls.add((path, body));
        final data = switch (path) {
          '/api/test/bt/selection' => {
            'task_id': [1, 2],
            'layout_revision': [1, 8],
            'files': [file(0), file(3)],
          },
          '/api/test/bt/selection/update' => null,
          '/api/test/bt/trackers/update' => {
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
    expect(calls.last.$1, '/api/test/bt/selection/update');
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

  testWidgets('桌面和移动详情只保留文件选择和 Tracker 配置', (tester) async {
    const detail = TaskSnapshot(
      key: _key,
      savePath: '',
      name: 'example',
      status: TaskStatus.paused,
      totalSize: 1,
      totalDone: 0,
      downloadRate: 0,
      uploadRate: 0,
      createdAtMs: 0,
      isDelete: false,
      announceAfterComplete: true,
    );
    for (final desktop in [true, false]) {
      await tester.pumpWidget(
        CupertinoApp(
          home: BtTaskControls(detail: detail, desktop: desktop),
        ),
      );
      expect(find.text('选择文件'), findsOneWidget);
      expect(find.text('Peer'), findsNothing);
      await tester.tap(find.text('Tracker 设置'));
      await tester.pumpAndSettle();
      expect(find.text('完成后继续定期通告'), findsOneWidget);
      expect(find.textContaining('自动刷新'), findsNothing);
      await tester.tap(find.byIcon(CupertinoIcons.xmark));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Tracker 设置无轮询，通告策略与地址可以分别提交', (tester) async {
    await tester.binding.setSurfaceSize(const Size(380, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CupertinoApp(
        home: BtTrackerDialog(task: _key, announce: true, save: tasks.updateTrackers),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('站点统计'), findsNothing);
    await tester.pump(const Duration(seconds: 12));
    expect(calls, isEmpty);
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
    await tester.pump(const Duration(seconds: 10));
    expect(calls, hasLength(2));
    expect(calls.every((c) => c.$1 == '/api/test/bt/trackers/update'), isTrue);
  });
}
