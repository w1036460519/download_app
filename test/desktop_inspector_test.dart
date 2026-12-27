import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' show GlassContainer, GlassSegmentedControl;
import 'package:download_app/utils/app_colors.dart';
import 'package:download_app/download_task.dart';
import 'package:download_app/engine/models/task_file.dart';
import 'package:download_app/engine/models/task_snapshot.dart';
import 'package:download_app/pages/desktop/task_files.dart';
import 'package:download_app/components/local_video_player.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:download_app/pages/desktop/task_inspector.dart';
import 'package:download_app/task_status.dart';
import 'package:fl_chart/fl_chart.dart' show LineBarSpot, LineChart;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:download_app/pages/home_page.dart';
import 'package:download_app/task_manager.dart';
import 'package:download_app/pages/desktop/desktop_drawer.dart';

void main() {
  test('只有 Android 和 iOS 允许播放，未下载完成不禁用入口', () {
    const partial = TaskFile(fileIndex: 1, name: 'demo.mp4', path: 'demo.mp4', totalSize: 100, totalDone: 12);
    const skipped = TaskFile(fileIndex: 2, name: 'song.mp3', path: 'song.mp3', totalSize: 100, selected: false);
    final previous = debugDefaultTargetPlatformOverride;
    try {
      for (final platform in TargetPlatform.values) {
        debugDefaultTargetPlatformOverride = platform;
        expect(
          LocalVideoPlayer.supportsFile(partial),
          platform == TargetPlatform.android || platform == TargetPlatform.iOS,
        );
        expect(LocalVideoPlayer.supportsFile(skipped), isFalse);
      }
    } finally {
      debugDefaultTargetPlatformOverride = previous;
    }
  });

  testWidgets('Windows DNS 失败显示可复制的原因，不泄露请求参数', (tester) async {
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'https://example.com/download');
    final task = DownloadTask(key: key, savePath: '/Downloads', rootName: 'download')..taskStatus = TaskStatus.error;
    const detail = TaskSnapshot(
      key: key,
      savePath: '/Downloads',
      name: 'download',
      status: TaskStatus.error,
      totalSize: -1,
      totalDone: 0,
      downloadRate: 0,
      uploadRate: 0,
      createdAtMs: 0,
      isDelete: false,
      failureKind: 'dns',
      lastError: 'error sending request for url (https://example.com/download?token=SECRET) -> dns error -> 不知道这样的主机。 (os error 11001)',
    );
    String? copied;
    await tester.pumpWidget(
      CupertinoApp(
        home: DesktopTaskInspector(
          task: task,
          readDetail: () => detail,
          status: task.taskStatus,
          fileCount: 0,
          files: null,
          tab: 0,
          onTab: (_) {},
          onCopy: (value) => copied = value,
          onClose: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.ancestor(of: find.text('失败原因'), matching: find.byType(Row)).first;
    await tester.tap(find.descendant(of: row, matching: find.byIcon(CupertinoIcons.doc_on_doc)));
    expect(copied, '域名解析失败（DNS）');
    expect(find.textContaining('SECRET'), findsNothing);
  });

  testWidgets('任务详情抽屉在明暗主题下均使用不透明底色', (tester) async {
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        CupertinoApp(
          theme: CupertinoThemeData(brightness: brightness),
          home: const DesktopDrawer(child: Text('详情内容')),
        ),
      );
      final drawer = find.byType(DesktopDrawer);
      final background = find.descendant(of: drawer, matching: find.byType(ColoredBox)).first;
      final color = tester.widget<ColoredBox>(background).color;
      expect(color, AppColors(tester.element(drawer)).surface);
      expect(color.a, 1);
      expect(find.descendant(of: drawer, matching: find.byType(GlassContainer)), findsNothing);
    }
  });

  testWidgets('右侧抽屉全高展示，支持复制路径、缩放、遮罩和 Esc 关闭', (tester) async {
    const key = TaskKey(clientId: 'demo', keyType: kKeyTypeLocal, naturalKey: 'panel');
    const path = '/Users/demo/Downloads/a-long-directory-name/example/complete-path';
    TaskManager.instance.addTask(DownloadTask(key: key, savePath: path, rootName: 'panel.zip'));
    addTearDown(() => TaskManager.instance.removeTask(key));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1080, 720));
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('panel.zip'));
    await tester.pumpAndSettle();
    final panel = find.byType(DesktopDrawer);
    expect(find.descendant(of: panel, matching: find.byType(GlassSegmentedControl)), findsOneWidget);
    final before = tester.getRect(panel);
    expect(find.text('下载链接'), findsNothing);
    expect(before.height, 720);
    expect(before.right, 1080);
    expect(before.width, closeTo(1080 * .48, .5));
    final copy = find.byIcon(CupertinoIcons.doc_on_doc);
    expect(find.text('复制'), findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(copy));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('复制路径'), findsOneWidget);
    await mouse.removePointer();
    await tester.tap(copy);
    await tester.pump();
    expect(copied, path);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    for (final (width, expected) in [(1600.0, 720.0), (800.0, 480.0), (380.0, 380.0)]) {
      await tester.binding.setSurfaceSize(Size(width, 720));
      await tester.pumpAndSettle();
      expect(tester.getRect(panel).right, width);
      expect(tester.getSize(panel).width, expected);
    }
    await tester.binding.setSurfaceSize(const Size(1080, 720));
    await tester.pumpAndSettle();
    final task = TaskManager.instance.tasks.single;
    expect(find.text('剩余时间'), findsOneWidget);
    for (final status in [TaskStatus.paused, TaskStatus.queued, TaskStatus.resolving, TaskStatus.error]) {
      task.taskStatus = status;
      await tester.pumpAndSettle();
      expect(find.text('剩余时间'), findsNothing);
    }
    task.taskStatus = TaskStatus.completed;
    await tester.pumpAndSettle();
    expect(find.text('剩余时间'), findsNothing);
    expect(find.text('任务状态'), findsOneWidget);
    expect(find.text('下载进度'), findsNothing);
    await tester.tapAt(const Offset(50, 300));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    await tester.tap(find.text('panel.zip'));
    await tester.pumpAndSettle();
    expect(panel, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
  });

  testWidgets('已完成任务从详情切换到文件页，收起后列表保留滚动位置', (tester) async {
    final manager = TaskManager.instance;
    for (var i = 0; i < 20; i++) {
      final key = TaskKey(clientId: 'test', keyType: kKeyTypeLocal, naturalKey: 'item$i');
      manager.addTask(
        DownloadTask(
          key: key,
          savePath: '/Downloads',
          rootName: 'item$i.zip',
          progress: 1,
          createTime: DateTime(2026, 1, 1, 0, i),
        )..taskStatus = TaskStatus.completed,
      );
      addTearDown(() => manager.removeTask(key));
    }
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.pumpAndSettle();
    await tester.drag(find.text('item18.zip'), const Offset(0, -300));
    await tester.pumpAndSettle();
    final entry = find.text('item13.zip');
    final before = tester.getTopLeft(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(DesktopTaskInspector), matching: find.text('文件')).first);
    await tester.pumpAndSettle();
    expect(find.text('暂无文件'), findsOneWidget);
    expect(find.text('实时速度'), findsNothing);
    await tester.tap(find.byIcon(CupertinoIcons.xmark).last);
    await tester.pumpAndSettle();
    expect(find.byType(DesktopDrawer), findsNothing);
    expect(tester.getTopLeft(entry), before);
  });

  testWidgets('桌面任务文件中的图片不会触发播放器或内置预览', (tester) async {
    const photo = TaskFile(fileIndex: 8, name: 'cover.JPG', path: 'cover.JPG', totalSize: 25);
    await tester.pumpWidget(CupertinoApp(home: const DesktopTaskFiles(files: [photo])));
    expect(find.text(photo.name), findsOneWidget);
    expect(find.ancestor(of: find.text(photo.name), matching: find.byType(CupertinoButton)), findsNothing);
  });

  testWidgets('文件树去掉公共根目录，刷新时保留折叠状态和最新文件', (tester) async {
    Future<void> show(int done) async {
      await tester.pumpWidget(
        CupertinoApp(
          home: DesktopTaskFiles(
            files: [
              TaskFile(
                fileIndex: 14,
                name: 'sample.mp4',
                path: 'root/video/sample.mp4',
                totalSize: 100,
                totalDone: done,
              ),
              const TaskFile(fileIndex: 21, name: 'readme.txt', path: 'root/readme.txt', totalSize: 10),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(40);
    expect(tester.widget<ListView>(find.byType(ListView)).padding, const EdgeInsetsDirectional.only(end: 16));
    Color? background(String name) {
      final row = find
          .ancestor(
            of: find.text(name),
            matching: find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration is BoxDecoration),
          )
          .first;
      return (tester.widget<DecoratedBox>(row).decoration as BoxDecoration).color;
    }

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    for (final name in ['readme.txt', 'video']) {
      await mouse.moveTo(tester.getCenter(find.text(name)));
      await tester.pump();
      expect(background(name), isNotNull);
      await mouse.moveTo(const Offset(10, 300));
      await tester.pump();
      expect(background(name), isNull);
    }
    await mouse.removePointer();
    expect(find.text('root'), findsNothing);
    expect(find.text('1 项'), findsOneWidget);
    expect(tester.getCenter(find.text('sample.mp4')).dy - tester.getCenter(find.text('video')).dy, 28);
    await tester.tap(find.text('video'));
    await tester.pumpAndSettle();
    await show(70);
    expect(find.text('sample.mp4'), findsNothing);
    await tester.tap(find.text('video'));
    await tester.pumpAndSettle();
    expect(find.ancestor(of: find.text('sample.mp4'), matching: find.byType(CupertinoButton)), findsNothing);
  });

  testWidgets('HTTP 详情、速度图与多线程进度纵向滚动，文件独立展示', (tester) async {
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'https://example.com/demo.zip');
    final task = DownloadTask(
      key: key,
      savePath: '/Downloads',
      rootName: 'demo.zip',
      progress: .75,
      totalSize: 200,
      totalDone: 150,
    );
    final detail = TaskSnapshot(
      key: key,
      savePath: '/Downloads',
      name: 'demo.zip',
      status: TaskStatus.downloading,
      totalSize: 200,
      totalDone: 150,
      downloadRate: 100,
      uploadRate: 0,
      createdAtMs: 0,
      isDelete: false,
      httpParts: const [HttpPart(0, 100, 100), HttpPart(100, 200, 50)],
      downloadRateHistory: List<double>.filled(100, 200),
    );
    String? copied;
    int tab = 0;
    await tester.pumpWidget(
      CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 460,
            height: 260,
            child: StatefulBuilder(
              builder: (_, update) => DesktopTaskInspector(
                task: task,
                readDetail: () => detail,
                status: task.taskStatus,
                fileCount: 1,
                files: const Text('sample'),
                tab: tab,
                onTab: (i) => update(() => tab = i),
                onCopy: (value) => copied = value,
                onClose: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final chart = find.byType(LineChart);
    final data = tester.widget<LineChart>(chart).data;
    final series = data.lineBarsData.first;
    final tooltip = data.lineTouchData.touchTooltipData;
    final item = tooltip.getTooltipItems([LineBarSpot(series, 0, series.spots.first)]).single!;
    expect(item.textStyle.fontSize, 12);
    expect(tooltip.tooltipPadding, const EdgeInsets.symmetric(horizontal: 8, vertical: 5));
    final right = tester.getTopRight(find.byType(DesktopTaskInspector)).dx;
    expect(right - tester.getTopRight(chart).dx, greaterThanOrEqualTo(16));
    expect(find.text('HTTPS'), findsOneWidget);
    expect(find.text('下载链接'), findsOneWidget);
    final linkRow = find.ancestor(of: find.text('下载链接'), matching: find.byType(Row)).first;
    final copyLink = find.descendant(of: linkRow, matching: find.byIcon(CupertinoIcons.doc_on_doc));
    await tester.ensureVisible(copyLink);
    await tester.pumpAndSettle();
    await tester.tap(copyLink);
    await tester.pump();
    expect(copied, key.naturalKey);
    expect(find.text('下载进度'), findsOneWidget);
    expect(find.text('75.0%'), findsOneWidget);
    final bars = find.byType(CupertinoLinearActivityIndicator);
    Iterable<double> fractions() =>
        tester.widgetList<CupertinoLinearActivityIndicator>(bars).map((bar) => bar.progress);
    expect(fractions(), [.75, 1, .5]);
    expect(tester.getSize(bars.first).height, 4);
    expect(tester.getCenter(bars.first).dy, tester.getCenter(find.text('下载进度')).dy);
    final tabs = find.byType(GlassSegmentedControl);
    final original = tester.widget<GlassSegmentedControl>(tabs);
    task.progress = .8;
    await tester.pump();
    expect(find.text('80.0%'), findsOneWidget);
    expect(fractions(), [.8, 1, .5]);
    expect(tester.widget<GlassSegmentedControl>(tabs), same(original));
    expect(tester.getTopLeft(find.text('实时速度')).dy, greaterThan(tester.getBottomLeft(find.text('任务名称')).dy));
    expect(tester.getTopLeft(find.text('多线程下载')).dy, greaterThan(tester.getBottomLeft(find.text('实时速度')).dy));
    await tester.ensureVisible(find.text('50.0%'));
    await tester.pumpAndSettle();
    expect(find.text('50.0%').hitTestable(), findsOneWidget);
    expect(right - tester.getTopRight(find.text('50.0%')).dx, greaterThanOrEqualTo(16));
    expect(find.text('100.0%'), findsOneWidget);
    expect(find.text('50.0%'), findsOneWidget);
    await tester.tap(find.text('文件'));
    await tester.pumpAndSettle();
    expect(find.text('sample'), findsOneWidget);
    expect(find.text('任务名称'), findsNothing);
  });
}
