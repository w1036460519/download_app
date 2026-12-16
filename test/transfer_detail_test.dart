import 'package:download_app/components/chart/download_speed_chart.dart';
import 'package:download_app/components/http_parts_card.dart';
import 'package:download_app/download_detail_page.dart';
import 'package:download_app/download_task.dart';
import 'package:download_app/engine/models/task_snapshot.dart';
import 'package:download_app/task_status.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show AdaptiveGlass, GlassAppBar, GlassProgressIndicator, GlassSegmentedControl;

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

  test('只有哈希时不展示下载链接，收到磁力链接后可复制', () {
    final task = DownloadTask(
      key: const TaskKey(clientId: 'demo', keyType: kKeyTypeBt, naturalKey: hash),
      savePath: '/Downloads',
    );
    addTearDown(task.dispose);
    expect(task.downloadLink(), isNull);
    expect(task.downloadLink(TaskSnapshot.fromJson({'magnet_link': magnet})), magnet);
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
    for (final value in [.25, 50.0, .75]) {
      task.progress = value;
      await tester.pump();
      expect(progress().progress, value > 1 ? value / 100 : value);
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
  testWidgets('实时单线和完成双线读取不同的槽位', (tester) async {
    final samples = List<double>.filled(100, -1)
      ..fillRange(0, 50, 10)
      ..[98] = 21
      ..[99] = 22;
    Widget chart(bool completed) => CupertinoApp(
      home: DownloadSpeedChart(
        samples: samples,
        completed: completed,
        uploadSamples: completed ? List.filled(100, 2.0) : const [],
      ),
    );
    await tester.pumpWidget(chart(false));
    final live = tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData;
    expect(live.single.spots.map((s) => s.y), [21, 22]);
    await tester.pumpWidget(chart(true));
    await tester.pump(const Duration(milliseconds: 500));
    final archived = tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData;
    expect(archived, hasLength(2));
    expect(archived.first.spots, hasLength(50));
    expect(archived.first.spots.last.y, 10);
    expect(archived.last.spots.last.y, 2);
  });
}
