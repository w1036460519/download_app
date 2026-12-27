import 'dart:async';

import 'package:download_app/components/chart/download_speed_chart.dart';
import 'package:download_app/components/http_parts_card.dart';
import 'package:download_app/download_detail_page.dart';
import 'package:download_app/download_task.dart';
import 'package:download_app/engine/download_engine_binding.dart' show DwResult, TaskDetails, TaskSnapshot, HttpPart;
import 'package:download_app/task_status.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show
        AdaptiveGlass,
        GlassAppBar,
        GlassBackdropGroup,
        GlassButton,
        GlassQuality,
        GlassProgressIndicator,
        GlassSegmentedControl;

void main() {
  const hash = '0123456789abcdef0123456789abcdef01234567';
  const url = 'https://example.org/%E4%B8%AD.zip?token=a%2Bb%3D&part=2#file';
  const magnet = 'magnet:?xt=urn:btih:$hash&dn=%E4%B8%AD&tr=https%3A%2F%2Ftracker.example.org';
  for (final (type, id, link) in [(kKeyTypeHttp, url, url), (kKeyTypeBt, hash, magnet)]) {
    testWidgets('移动端详情复制完整下载链接 $type', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'] as String;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final task = DownloadTask(
        key: TaskKey(clientId: 'demo', keyType: type, naturalKey: id),
        savePath: '/Downloads',
        rootName: 'demo.zip',
        magnetLink: type == kKeyTypeBt ? magnet : '',
        taskStatus: TaskStatus.deleting,
      );
      addTearDown(task.dispose);
      await tester.pumpWidget(CupertinoApp(home: DownloadDetailPage(task: task)));
      await tester.pumpAndSettle();
      final row = find.ancestor(of: find.text('下载链接'), matching: find.byType(Row)).first;
      final copy = find.descendant(of: row, matching: find.byIcon(CupertinoIcons.doc_on_doc));
      await tester.ensureVisible(copy);
      await tester.pumpAndSettle();
      await tester.tap(copy);
      await tester.pump();
      expect(copied, link);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('移动端失败任务保留继续入口', (tester) async {
    final task = DownloadTask(
      key: const TaskKey(clientId: 'demo', keyType: kKeyTypeHttp, naturalKey: url),
      savePath: '/Downloads',
      rootName: 'demo.zip',
      taskStatus: TaskStatus.error,
    );
    addTearDown(task.dispose);
    task.failureKind = 'http_status';
    task.httpStatus = 403;
    expect(task.failureReason(null), 'HTTP 403，服务器拒绝访问');
    final request = Completer<DwResult<TaskDetails>>();
    await tester.pumpWidget(
      CupertinoApp(
        home: DownloadDetailPage(task: task, readTask: (_) => request.future),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('继续'), findsOneWidget);
    final group = GlassBackdropGroup.keyOf(tester.element(find.text('继续')));
    expect(group, isNotNull);
    expect(GlassBackdropGroup.keyOf(tester.element(find.text('删除'))), same(group));
    expect(tester.widget<GlassButton>(find.widgetWithText(GlassButton, '继续')).quality, GlassQuality.premium);
    expect(find.text('暂停'), findsNothing);
  });

  testWidgets('切换暂停任务时取消旧重试，持续连接失败最多重试两次', (tester) async {
    DownloadTask paused(String id) => DownloadTask(
      key: TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: id),
      savePath: '/Downloads',
      taskStatus: TaskStatus.paused,
    );
    final first = paused('first');
    final next = paused('next');
    addTearDown(first.dispose);
    addTearDown(next.dispose);
    final calls = <TaskKey>[];
    Future<void> show(DownloadTask task) => tester.pumpWidget(
      CupertinoApp(
        home: DownloadDetailPage(
          task: task,
          onCollapse: () {},
          readTask: (key) async {
            calls.add(key);
            return const DwResult(code: 2);
          },
        ),
      ),
    );
    await show(first);
    await tester.pump();
    await show(next);
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(calls, [first.key, next.key, next.key, next.key]);
    expect(find.text('暂无速率数据'), findsOneWidget);
  });

  for (final desktop in [true, false]) {
    testWidgets('${desktop ? "桌面" : "移动端"}暂停任务详情连接失败后自动重试并恢复曲线', (tester) async {
      const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: url);
      final task = DownloadTask(key: key, savePath: '/Downloads', taskStatus: TaskStatus.paused);
      addTearDown(task.dispose);
      var calls = 0;
      await tester.pumpWidget(
        CupertinoApp(
          home: DownloadDetailPage(
            task: task,
            onCollapse: desktop ? () {} : null,
            readTask: (_) async {
              if (++calls == 1) return const DwResult(code: 2);
              const snapshot = TaskSnapshot(
                key: key,
                name: 'data.zip',
                savePath: '/Downloads',
                status: TaskStatus.paused,
                totalSize: 200,
                totalDone: 150,
                downloadRate: 0,
                uploadRate: 0,
                createdAtMs: 1,
                isDelete: false,
                downloadRateHistory: [120, 240],
              );
              return const DwResult(code: 0, data: (snapshot: snapshot, files: []));
            },
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.byType(LineChart), findsOneWidget);
      expect(find.text('暂无速率数据'), findsNothing);
    });

    testWidgets('${desktop ? "桌面" : "移动端"} HTTP 分片按实时进度展示，写满等待刷盘后更新完成标记', (tester) async {
      const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: url);
      final task = DownloadTask(key: key, savePath: '/Downloads', totalSize: 200, totalDone: 150, progress: .75);
      addTearDown(task.dispose);
      var parts = const [HttpPart(0, 100, 100, synced: 90), HttpPart(100, 200, 50, synced: 25)];
      await tester.pumpWidget(
        CupertinoApp(
          home: DownloadDetailPage(
            task: task,
            onCollapse: desktop ? () {} : null,
            readTask: (_) async {
              final snapshot = TaskSnapshot(
                key: key,
                savePath: task.savePath,
                name: 'data.zip',
                status: task.taskStatus,
                totalSize: task.totalSize,
                totalDone: task.totalDone,
                downloadRate: 0,
                uploadRate: 0,
                createdAtMs: 1,
                isDelete: false,
                httpParts: parts,
                downloadRateHistory: task.isPaused
                    ? const []
                    : parts.first.completed
                    ? const [120, 240, 360]
                    : const [120, 240],
              );
              return DwResult(code: 0, data: (snapshot: snapshot, files: const []));
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (!desktop) {
        await tester.scrollUntilVisible(find.byType(HttpPartsCard), 250, scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
      }
      expect(find.text('多线程下载'), findsOneWidget);
      expect(find.text('任务优先级'), findsNothing);
      expect(find.text('暂无速率数据'), findsNothing);
      final lines = tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData;
      expect(lines.single.spots.map((spot) => spot.y), [120, 240]);
      expect(find.text('50.0%'), findsOneWidget);
      expect(find.text('待同步'), findsOneWidget);
      if (!desktop) expect(find.text('已完成 0/2'), findsOneWidget);
      parts = [const HttpPart(0, 100, 100), parts.last];
      task.applyUpdate((_) {});
      await tester.pumpAndSettle();
      final updated = tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData;
      expect(updated.single.spots.map((spot) => spot.y), [120, 240, 360]);
      expect(find.text('待同步'), findsNothing);
      expect(find.text('100.0%'), findsOneWidget);
      if (!desktop) expect(find.text('已完成 1/2'), findsOneWidget);
      parts = const [HttpPart(0, 200, 150)];
      task.taskStatus = TaskStatus.paused;
      await tester.pumpAndSettle();
      expect(find.text('多线程下载'), findsNothing);
      final paused = tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData;
      expect(paused.single.spots.map((spot) => spot.y), [120, 240, 360]);
    });

    testWidgets('${desktop ? "桌面" : "移动端"}详情仅排队和解析时显示等待原因，优先采用最新快照', (tester) async {
      const key = TaskKey(clientId: 'test', keyType: kKeyTypeBt, naturalKey: 'link', kernelId: (1, 1));
      final task = DownloadTask(key: key, savePath: '/Downloads', taskStatus: TaskStatus.queued, statusHint: '等待联网');
      addTearDown(task.dispose);
      String? hint;
      await tester.pumpWidget(
        CupertinoApp(
          home: DownloadDetailPage(
            task: task,
            onCollapse: desktop ? () {} : null,
            readTask: (_) async {
              final snapshot = TaskSnapshot(
                key: key,
                savePath: task.savePath,
                name: 'demo',
                status: task.taskStatus,
                statusHint: hint,
                totalSize: 1024,
                totalDone: 700,
                verifiedBytes: 600,
                recoverableBytes: 500,
                sessionDownload: 800,
                sessionUpload: 300,
                downloadRate: 0,
                uploadRate: 0,
                createdAtMs: 1,
                isDelete: false,
              );
              return DwResult(code: 0, data: (snapshot: snapshot, files: const []));
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('等待联网'), findsWidgets);
      for (final text in ['已校验', '600 B', '可恢复', '500 B', '本次正文 ↓', '800 B', '本次正文 ↑', '300 B']) {
        expect(find.text(text), findsOneWidget);
      }
      hint = '准备文件';
      task.taskStatus = TaskStatus.resolving;
      await tester.pumpAndSettle();
      expect(find.textContaining('准备文件'), findsWidgets);
      expect(find.textContaining('等待联网'), findsNothing);
      task.taskStatus = TaskStatus.paused;
      await tester.pumpAndSettle();
      expect(find.textContaining('准备文件'), findsNothing);
      expect(find.textContaining('暂停'), findsWidgets);
    });
  }

  test('只有哈希时不展示下载链接，收到磁力链接后可复制', () {
    final task = DownloadTask(
      key: const TaskKey(clientId: 'demo', keyType: kKeyTypeBt, naturalKey: hash),
      savePath: '/Downloads',
    );
    addTearDown(task.dispose);
    expect(task.downloadLink(), isNull);
    final detail = TaskSnapshot(
      key: task.key!,
      savePath: task.savePath,
      name: 'demo',
      magnetLink: magnet,
      status: TaskStatus.resolving,
      totalSize: -1,
      totalDone: 0,
      downloadRate: 0,
      uploadRate: 0,
      createdAtMs: 1,
      isDelete: false,
    );
    expect(task.downloadLink(detail), magnet);
  });

  testWidgets('详情只为当前任务加载，合并慢请求期间的更新，迟到结果不会覆盖新任务', (tester) async {
    final requests = <Completer<DwResult<TaskDetails>>>[];
    DownloadTask task(String id) => DownloadTask(
      key: TaskKey(clientId: 'demo', keyType: kKeyTypeHttp, naturalKey: 'https://example.org/$id'),
      savePath: '/Downloads',
      rootName: id,
      downloadRate: 10,
      totalSize: 100,
    );
    final first = task('first');
    final next = task('next');
    addTearDown(first.dispose);
    addTearDown(next.dispose);
    Future<void> show(DownloadTask current) => tester.pumpWidget(
      CupertinoApp(
        home: DownloadDetailPage(
          task: current,
          readTask: (key) {
            expect(key, current.key);
            final request = Completer<DwResult<TaskDetails>>();
            requests.add(request);
            return request.future;
          },
        ),
      ),
    );
    void respond(int index, DownloadTask current, String name) {
      final snapshot = TaskSnapshot(
        key: current.key!,
        savePath: current.savePath,
        name: name,
        status: current.taskStatus,
        totalSize: 100,
        totalDone: 10,
        downloadRate: 10,
        uploadRate: 0,
        createdAtMs: 1,
        modifiedAtMs: index + 1,
        isDelete: false,
      );
      requests[index].complete(DwResult(code: 0, data: (snapshot: snapshot, files: const [])));
    }

    await show(first);
    expect(requests, hasLength(1));
    await show(next);
    expect(requests, hasLength(2));
    next.totalDone = 10;
    next.totalDone = 20;
    expect(requests, hasLength(2));
    respond(1, next, 'next-v1.zip');
    await tester.pumpAndSettle();
    expect(requests, hasLength(3));
    respond(2, next, 'next-v2.zip');
    await tester.pumpAndSettle();
    expect(find.text('next-v2.zip'), findsWidgets);
    respond(0, first, 'stale.zip');
    await tester.pumpAndSettle();
    expect(find.text('stale.zip'), findsNothing);
    expect(find.text('next-v2.zip'), findsWidgets);

    next.downloadRate = 0;
    expect(requests, hasLength(4));
    next.totalDone = 30;
    await tester.pumpWidget(const SizedBox.shrink());
    respond(3, next, 'closed.zip');
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情使用 Cupertino 进度条，连续更新时复用玻璃卡片、导航和分段控件', (tester) async {
    const key = TaskKey(clientId: 'demo', keyType: kKeyTypeLocal, naturalKey: 'detail');
    final task = DownloadTask(key: key, savePath: '/Downloads', rootName: 'demo.zip', totalSize: 100);
    addTearDown(task.dispose);
    await tester.pumpWidget(CupertinoApp(home: DownloadDetailPage(task: task)));
    await tester.pumpAndSettle();
    final nav = tester.widget<GlassAppBar>(find.byType(GlassAppBar));
    final tabs = tester.widget<GlassSegmentedControl>(find.byType(GlassSegmentedControl));
    final bar = find.byType(CupertinoLinearActivityIndicator);
    CupertinoLinearActivityIndicator progress() => tester.widget<CupertinoLinearActivityIndicator>(bar);
    final card = find.ancestor(of: bar, matching: find.byType(AdaptiveGlass)).first;
    final glass = tester.widget<AdaptiveGlass>(card);
    expect(find.byType(GlassProgressIndicator), findsNothing);
    expect(progress().height, 4);
    expect(progress().progress, 0);
    for (final value in [.25, .5, .75]) {
      task.progress = value;
      await tester.pump();
      expect(progress().progress, value);
      expect(tester.widget<AdaptiveGlass>(card), same(glass));
      expect(tester.widget<GlassAppBar>(find.byType(GlassAppBar)), same(nav));
      expect(tester.widget<GlassSegmentedControl>(find.byType(GlassSegmentedControl)), same(tabs));
    }
    task.taskStatus = TaskStatus.completed;
    await tester.pump();
    expect(progress().progress, 1);
    expect(find.text('剩余时间'), findsNothing);
  });

  testWidgets('速率采样未变化时复用曲线，采样变化时直接显示最新数据', (tester) async {
    Widget chart(double speed) => CupertinoApp(home: DownloadSpeedChart(samples: List<double>.filled(100, speed)));
    LineChart line() => tester.widget<LineChart>(find.byType(LineChart));
    await tester.pumpWidget(chart(10));
    final original = line();
    await tester.pumpWidget(chart(10));
    expect(line(), same(original));
    await tester.pumpWidget(chart(20));
    expect(line().duration, Duration.zero);
    expect(line().data.lineBarsData.single.spots.last.y, 20);
  });

  testWidgets('暂停分片在窄屏显示实际百分比', (tester) async {
    await tester.pumpWidget(
      const CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 240,
            child: HttpPartsCard(parts: [HttpPart(0, 100, 100), HttpPart(100, 200, 33), HttpPart(200, 220, 0)]),
          ),
        ),
      ),
    );
    final bars = tester.widgetList<CupertinoLinearActivityIndicator>(find.byType(CupertinoLinearActivityIndicator));
    expect(bars.map((bar) => bar.progress), [1, .33, 0]);
    expect(bars.map((bar) => bar.height), everyElement(4));
    expect(find.byType(GlassProgressIndicator), findsNothing);
    expect(find.text('多线程下载'), findsOneWidget);
    expect(find.descendant(of: find.byType(HttpPartsCard), matching: find.byType(AdaptiveGlass)), findsOneWidget);
    expect(find.text('已完成 1/3'), findsOneWidget);
    expect(find.text('33.0%'), findsOneWidget);
    expect(find.text('0.0%'), findsOneWidget);
    final second = tester.getRect(find.text('33.0%'));
    final third = tester.getRect(find.text('0.0%'));
    expect(second.right, third.right);
    expect(second.bottom, lessThan(third.top));
  });

  testWidgets('分片数据相同不刷新表格，进度变化时复用玻璃背景', (tester) async {
    Widget page(int done) =>
        CupertinoApp(home: HttpPartsCard(parts: [HttpPart(0, 100, done), const HttpPart(100, 200, 0)]));
    await tester.pumpWidget(page(25));
    final card = tester.widget<AdaptiveGlass>(find.byType(AdaptiveGlass));
    final table = tester.widget<Table>(find.byType(Table));
    await tester.pumpWidget(page(25));
    expect(tester.widget<Table>(find.byType(Table)), same(table));
    await tester.pumpWidget(page(75));
    expect(find.text('75.0%'), findsOneWidget);
    expect(
      tester.widget<CupertinoLinearActivityIndicator>(find.byType(CupertinoLinearActivityIndicator).first).progress,
      .75,
    );
    expect(tester.widget<AdaptiveGlass>(find.byType(AdaptiveGlass)), same(card));
  });
  testWidgets('HTTP 从第一个采样点开始显示，实时窗口保留最新的 50 个点', (tester) async {
    await tester.pumpWidget(const CupertinoApp(home: DownloadSpeedChart(samples: [])));
    expect(find.text('暂无速率数据'), findsOneWidget);
    for (final count in [1, 2, 49, 50, 51, 60, 99, 100]) {
      final samples = List.generate(count, (i) => i.toDouble());
      await tester.pumpWidget(CupertinoApp(home: DownloadSpeedChart(samples: samples)));
      expect(find.text('暂无速率数据'), findsNothing, reason: '样本数 $count');
      final line = tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData.single;
      expect(line.spots.map((spot) => spot.y), samples.skip(count > 50 ? count - 50 : 0));
    }
  });

  testWidgets('完成后展示内核按时间返回的完整历史，下载和上传保留最新采样', (tester) async {
    final samples = List.generate(100, (i) => i.toDouble());
    await tester.pumpWidget(
      CupertinoApp(
        home: DownloadSpeedChart(samples: samples, completed: true, uploadSamples: samples.reversed.toList()),
      ),
    );
    final archived = tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData;
    expect(archived, hasLength(2));
    expect(archived.first.spots.map((spot) => spot.y), samples);
    expect(archived.last.spots.map((spot) => spot.y), samples.reversed);
  });
}
