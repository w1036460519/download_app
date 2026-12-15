import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' show GlassSegmentedControl;
import 'package:download_app/download_task.dart';
import 'package:download_app/engine/models/task_file.dart';
import 'package:download_app/engine/models/task_snapshot.dart';
import 'package:download_app/pages/desktop/task_files.dart';
import 'package:download_app/pages/desktop/task_inspector.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:download_app/pages/home_page.dart';
import 'package:download_app/task_manager.dart';
import 'package:download_app/pages/desktop/desktop_drawer.dart';

void main() {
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
    final before = tester.getRect(panel);
    expect(before.height, 720);
    expect(before.right, 1080);
    expect(before.width, closeTo(1080 * .42, .5));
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
    for (final (width, expected) in [(1600.0, 620.0), (800.0, 420.0), (380.0, 380.0)]) {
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

  testWidgets('已完成任务从文件夹按钮进入文件页，收起后列表保留滚动位置', (tester) async {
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
    final row = find.byKey(ObjectKey(manager.byNaturalKey('item13')));
    await tester.tap(find.descendant(of: row, matching: find.byIcon(CupertinoIcons.folder)));
    await tester.pumpAndSettle();
    expect(find.text('暂无文件'), findsOneWidget);
    expect(find.text('实时速度'), findsNothing);
    await tester.tap(find.byIcon(CupertinoIcons.xmark).last);
    await tester.pumpAndSettle();
    expect(find.byType(DesktopDrawer), findsNothing);
    expect(tester.getTopLeft(entry), before);
  });

  testWidgets('桌面文件树使用独立的图片预览回调，禁用时不可打开', (tester) async {
    const photo = TaskFile(fileIndex: 8, name: 'cover.JPG', path: 'cover.JPG', totalSize: 25);
    TaskFile? viewed;
    Future<void> show({required bool enabled}) => tester.pumpWidget(
      CupertinoApp(
        home: DesktopTaskFiles(
          files: const [photo],
          onViewImage: enabled ? (file) => viewed = file : null,
          onPlay: (_) => fail('图片应使用预览入口'),
        ),
      ),
    );
    await show(enabled: true);
    await tester.tap(find.text(photo.name));
    expect(viewed, same(photo));
    await show(enabled: false);
    expect(find.ancestor(of: find.text(photo.name), matching: find.byType(CupertinoButton)), findsNothing);
  });

  testWidgets('文件树去掉公共根目录，刷新时保留折叠状态和最新文件', (tester) async {
    TaskFile? played;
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
            onPlay: (file) => played = file,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(40);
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
    await tester.tap(find.text('sample.mp4'));
    expect(played?.totalDone, 70);
    expect(played?.fileIndex, 14);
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
    const detail = TaskSnapshot(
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
      httpParts: [HttpPart(0, 100, 100), HttpPart(100, 200, 50)],
    );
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
                onCopy: () {},
                onClose: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('HTTPS'), findsOneWidget);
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
    expect(find.text('100.0%'), findsOneWidget);
    expect(find.text('50.0%'), findsOneWidget);
    await tester.tap(find.text('文件'));
    await tester.pumpAndSettle();
    expect(find.text('sample'), findsOneWidget);
    expect(find.text('任务名称'), findsNothing);
  });
}
