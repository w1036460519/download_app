import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/bt_task_controls.dart';
import 'package:download_app/components/file_list_row.dart';
import 'package:download_app/engine/bt_tasks.dart';
import 'package:download_app/engine/download_engine_binding.dart';
import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/kernel_tasks.dart';
import 'package:download_app/utils/app_colors.dart';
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
  const peer = {
    'endpoint': '[2001:db8:1234:5678:abcd:ef01:2345:6789]:6881',
    'swarm': 'V1',
    'state': 'connected',
    'sources': {'tracker': true, 'dht': true, 'pex': false},
    'successes': 2,
    'failures': 3,
    'transport_failures': 1,
    'validation_failures': 0,
  };
  const tracker = {
    'index': 1,
    'endpoint': 'udp://tracker.example.org:6969',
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
          '/api/test/bt/peers' => [peer],
          '/api/test/bt/trackers' => [tracker],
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

  for (final brightness in Brightness.values) {
    for (final contrast in [false, true]) {
      testWidgets('Tracker 和 Peer 圆点使用动态系统色 $brightness 增强对比度 $contrast', (tester) async {
        final dots = find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).shape == BoxShape.circle,
        );
        Future<void> verify(Widget dialog, List<CupertinoDynamicColor> expected) async {
          await tester.pumpWidget(
            CupertinoApp(
              theme: CupertinoThemeData(brightness: brightness),
              home: MediaQuery(
                data: MediaQueryData(platformBrightness: brightness, highContrast: contrast),
                child: dialog,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(dots, findsNWidgets(expected.length));
          for (var i = 0; i < expected.length; i++) {
            final dot = dots.at(i);
            final context = tester.element(dot);
            final decoration = tester.widget<Container>(dot).decoration as BoxDecoration;
            expect(decoration.color, CupertinoDynamicColor.resolve(expected[i], context));
          }
        }

        await verify(
          BtTrackerDialog(
            task: _key,
            live: false,
            announce: true,
            load: (_) async => DwResult(
              code: 0,
              data: [
                for (final (index, state) in ['available', 'timeout', 'empty', 'unchecked', 'pending'].indexed)
                  BtTracker.fromJson({...tracker, 'index': index + 1, 'state': state, 'in_flight': state == 'pending'}),
              ],
            ),
          ),
          [
            CupertinoColors.systemGreen,
            CupertinoColors.systemRed,
            CupertinoColors.systemOrange,
            CupertinoColors.systemGrey,
            CupertinoColors.systemBlue,
          ],
        );
        await tester.tap(find.text('4 Peer').first);
        await tester.pumpAndSettle();
        final label = find.text('可用');
        expect(tester.widget<Text>(label).style!.color, AppColors(tester.element(label)).success);

        await verify(
          BtPeerDialog(
            task: _key,
            live: false,
            load: (_) async => DwResult(
              code: 0,
              data: [
                for (final (index, state) in ['connected', 'backoff', 'connecting', 'idle'].indexed)
                  BtPeer.fromJson({...peer, 'endpoint': '192.0.2.${index + 1}:6881', 'state': state}),
              ],
            ),
          ),
          [
            CupertinoColors.systemGreen,
            CupertinoColors.systemRed,
            CupertinoColors.systemBlue,
            CupertinoColors.systemGrey,
          ],
        );
      });
    }
  }

  testWidgets('已停止分享的完成任务只读取一次 Peer 和 Tracker', (tester) async {
    for (final dialog in [
      BtPeerDialog(task: _key, live: false, load: tasks.peers),
      BtTrackerDialog(task: _key, live: false, announce: true, load: tasks.trackers),
    ]) {
      calls.clear();
      await tester.pumpWidget(CupertinoApp(home: dialog));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 12));
      expect(calls, hasLength(1));
    }
  });

  testWidgets('Tracker 统计定时刷新，通告策略与地址可以分别提交', (tester) async {
    await tester.binding.setSurfaceSize(const Size(380, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CupertinoApp(
        home: BtTrackerDialog(task: _key, announce: true, load: tasks.trackers, save: tasks.updateTrackers),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('4 Peer'), findsOneWidget);
    expect(find.text('耗时 25 ms'), findsNothing);
    expect(find.text('可用'), findsNothing);
    await tester.tap(find.text(tracker['endpoint'] as String));
    await tester.pumpAndSettle();
    expect(find.text('可用'), findsOneWidget);
    expect(find.text('udp://tracker.example.org:6969'), findsOneWidget);
    expect(find.text('耗时 25 ms'), findsOneWidget);
    expect(find.text('接收 1.5 KB'), findsOneWidget);
    expect(find.text('发送 42 B'), findsOneWidget);
    expect(find.textContaining('累计接纳 8 / 12'), findsOneWidget);
    expect(find.textContaining('做种 '), findsNothing);
    expect(find.textContaining('建议间隔'), findsNothing);
    expect(find.textContaining('上次通告'), findsNothing);
    expect(find.textContaining('下次通告'), findsNothing);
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
    await tester.pump(const Duration(seconds: 10));
    expect(calls, hasLength(4));
    expect(calls.last.$1, '/api/test/bt/trackers');
  });

  testWidgets('待首次通告的站点自动更新，关闭弹窗后停止刷新', (tester) async {
    var reads = 0;
    final pending = BtTracker.fromJson({...tracker, 'state': 'unchecked', 'requests': 0, 'elapsed_ms': null});
    await tester.pumpWidget(
      CupertinoApp(
        home: BtTrackerDialog(
          task: _key,
          announce: true,
          load: (_) async => DwResult(code: 0, data: [reads++ == 0 ? pending : BtTracker.fromJson(tracker)]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('待首次通告'), findsNothing);
    await tester.tap(find.text(tracker['endpoint'] as String));
    await tester.pumpAndSettle();
    expect(find.text('待首次通告'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('可用'), findsOneWidget);
    await tester.tap(find.text('4 Peer'));
    await tester.pumpAndSettle();
    expect(find.text('可用'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
    expect(reads, 2);
  });

  testWidgets('Peer 从空记录更新到等待重试，显示冷却时间', (tester) async {
    var reads = 0;
    final retry = BtPeer.fromJson({
      ...peer,
      'state': 'backoff',
      'next_at_ms': DateTime(2026, 7, 8, 10, 15, 30).millisecondsSinceEpoch,
    });
    await tester.pumpWidget(
      CupertinoApp(
        home: BtPeerDialog(
          task: _key,
          load: (_) async => DwResult(code: 0, data: reads++ == 0 ? <BtPeer>[] : [retry]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('暂无 Peer 记录'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('等待重试'), findsNothing);
    await tester.tap(find.text(peer['endpoint'] as String));
    await tester.pumpAndSettle();
    expect(find.text('等待重试'), findsOneWidget);
    expect(find.text('冷却结束 2026-07-08 10:15:30'), findsOneWidget);
  });

  testWidgets('Peer 刷新重排时按地址和协议保留展开项', (tester) async {
    final v1 = BtPeer.fromJson(peer);
    final v2 = BtPeer.fromJson({...peer, 'swarm': 'V2', 'state': 'connecting', 'successes': 0});
    var reads = 0;
    await tester.pumpWidget(
      CupertinoApp(
        home: BtPeerDialog(
          task: _key,
          load: (_) async => DwResult(code: 0, data: reads++ == 0 ? [v1, v2] : [v2, v1]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已连接'), findsNothing);
    await tester.tap(find.text('交付 2 次'));
    await tester.pumpAndSettle();
    expect(find.text('已连接'), findsOneWidget);
    expect(find.text('连接中'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('交付 2 次')).dy, greaterThan(tester.getTopLeft(find.text('交付 0 次')).dy));
    expect(find.text('V1 · Tracker / DHT'), findsOneWidget);
    expect(find.text('V2 · Tracker / DHT'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final size in [const Size(360, 640), const Size(1024, 768)]) {
    testWidgets('Peer 显示 IPv6、来源和双列统计，关闭后停止刷新 $size', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        CupertinoApp(
          home: BtPeerDialog(task: _key, load: tasks.peers),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls.single.$2, {
        'task_id': [1, 2],
      });
      expect(find.text(peer['endpoint'] as String), findsOneWidget);
      expect(find.text('交付 2 次'), findsOneWidget);
      expect(find.text('V1 · Tracker / DHT'), findsNothing);
      await tester.tap(find.text(peer['endpoint'] as String));
      await tester.pumpAndSettle();
      expect(find.text('V1 · Tracker / DHT'), findsOneWidget);
      expect(find.text('已连接'), findsOneWidget);
      final left = tester.getTopLeft(find.text('有效交付 2 次'));
      final right = tester.getTopLeft(find.text('累计失败 3 次'));
      expect(left.dy, right.dy);
      expect(left.dx, lessThan(right.dx));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(calls, hasLength(2));
      expect(find.text('已连接'), findsOneWidget);
      await tester.tap(find.text('交付 2 次'));
      await tester.pumpAndSettle();
      expect(find.text('已连接'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 9));
      expect(calls, hasLength(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Tracker 按秒显示站点间隔，按本地时间显示实际调度，保留零值 $size', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final last = DateTime(2026, 7, 8, 10, 15, 30);
      final entry = BtTracker.fromJson({
        ...tracker,
        'interval': 1800,
        'min_interval': 60,
        'retry_interval': 90,
        'last_announce_at': last.millisecondsSinceEpoch,
        'next_at_ms': last.add(const Duration(seconds: 90)).millisecondsSinceEpoch,
        'seeders': 0,
        'leechers': 9,
      });
      await tester.pumpWidget(
        CupertinoApp(
          home: BtTrackerDialog(
            task: _key,
            announce: true,
            load: (_) async => DwResult(code: 0, data: [entry]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('4 Peer'), findsOneWidget);
      expect(find.text('做种 0'), findsNothing);
      await tester.tap(find.text(tracker['endpoint'] as String));
      await tester.pumpAndSettle();
      expect(find.text('做种 0'), findsOneWidget);
      expect(find.text('下载中 9'), findsOneWidget);
      final left = tester.getTopLeft(find.text('做种 0'));
      final right = tester.getTopLeft(find.text('下载中 9'));
      expect(left.dy, right.dy);
      expect(left.dx, lessThan(right.dx));
      expect(find.text('建议间隔 1800 秒'), findsOneWidget);
      expect(find.text('最短间隔 60 秒'), findsOneWidget);
      expect(find.text('失败重试 90 秒'), findsOneWidget);
      expect(find.text('上次通告 2026-07-08 10:15:30'), findsOneWidget);
      expect(find.text('下次通告 2026-07-08 10:17:00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
