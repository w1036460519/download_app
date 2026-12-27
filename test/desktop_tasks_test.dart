import 'dart:io' show Platform;

import 'package:path/path.dart' as p;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/pages/home_page.dart';
import 'package:download_app/pages/desktop/hover_row.dart';
import 'package:download_app/pages/desktop/delete_tasks_dialog.dart';
import 'package:flutter/services.dart';
import 'package:download_app/download_task.dart';
import 'package:download_app/settings_manager.dart';
import 'package:download_app/task_manager.dart';
import 'package:download_app/task_status.dart';
import 'package:download_app/utils/app_colors.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show
        AdaptiveGlass,
        GlassBackdropGroup,
        GlassButton,
        GlassContextMenuAction,
        GlassMenu,
        GlassMenuItem,
        GlassProgressIndicator,
        GlassQuality,
        GlassTextArea,
        GlassTextField;

void main() {
  testWidgets('桌面任务选择列支持整列点击、部分选中、全选和取消批量删除', (tester) async {
    await tester.binding.setSurfaceSize(const Size(680, 500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (var i = 0; i < 100; i++) {
      final name = '$i.zip';
      final key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'https://example.com/$name');
      TaskManager.instance.addTask(DownloadTask(key: key, savePath: '/Downloads', rootName: name));
      addTearDown(() => TaskManager.instance.removeTask(key));
    }
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.pumpAndSettle();
    final boxes = find.byType(CupertinoCheckbox);
    await tester.tapAt(tester.getTopLeft(boxes.at(1)) + const Offset(3, 4));
    await tester.pumpAndSettle();
    expect(tester.widget<CupertinoCheckbox>(boxes.first).value, isNull);
    expect(find.text('按时间排序'), findsNothing);
    expect(find.text('删除 1 项'), findsOneWidget);
    await tester.tap(boxes.first);
    await tester.pumpAndSettle();
    expect(tester.widget<CupertinoCheckbox>(boxes.first).value, isTrue);
    final delete = find.text('删除 100 项');
    final red = CupertinoColors.systemRed.resolveFrom(tester.element(delete));
    final button = find.widgetWithText(GlassButton, '删除 100 项');
    final trash = find.descendant(of: button, matching: find.byIcon(CupertinoIcons.trash));
    expect(tester.widget<Icon>(trash).color, red);
    expect(tester.widget<Text>(delete).style?.color, red);
    expect(tester.renderObject<RenderParagraph>(delete).didExceedMaxLines, isFalse);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('删除任务'), findsOneWidget);
    expect(find.text('删除 100 项'), findsWidgets);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消选择'));
    await tester.pumpAndSettle();
    expect(find.text('按时间排序'), findsOneWidget);
    expect(tester.widgetList<CupertinoCheckbox>(boxes).every((box) => box.value == false), isTrue);
  });

  testWidgets('桌面搜索清空后恢复任务，排序弹窗可切换字段、反向和点外部关闭', (tester) async {
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeLocal, naturalKey: 'example');
    TaskManager.instance.addTask(DownloadTask(key: key, savePath: '/Downloads', rootName: 'example.zip'));
    final settings = SettingsManager.instance;
    final previous = (settings.sortMode, settings.sortAscending);
    addTearDown(() {
      TaskManager.instance.removeTask(key);
      settings.sortMode = previous.$1;
      settings.sortAscending = previous.$2;
    });
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.enterText(find.byType(GlassTextField), 'missing');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的任务'), findsOneWidget);
    await tester.tap(find.byIcon(CupertinoIcons.clear_circled_solid));
    await tester.pumpAndSettle();
    expect(find.text('example.zip'), findsOneWidget);
    for (final ascending in [false, true]) {
      await tester.tap(find.text(ascending ? '按名称排序' : '按时间排序'));
      await tester.pumpAndSettle();
      final option = find.widgetWithText(GlassMenuItem, '名称');
      expect(option, findsOneWidget);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(settings.sortMode, TaskSortMode.name);
      expect(settings.sortAscending, ascending);
      expect(option, findsNothing);
    }
    await tester.tap(find.text('添加任务'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(GlassMenuItem, '添加链接'), findsOneWidget);
    expect(find.widgetWithText(GlassMenuItem, '添加文件'), findsOneWidget);
    expect(find.byType(GlassMenu), findsNWidgets(2));
    await tester.tapAt(const Offset(20, 380));
    await tester.pumpAndSettle();
    expect(find.text('添加链接'), findsNothing);
  });

  testWidgets('添加链接打开后菜单自动收起，关闭弹窗后可重新打开菜单', (tester) async {
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('添加任务'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(GlassMenuItem, '添加链接'));
      await tester.pumpAndSettle();
      expect(find.byType(GlassTextArea), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(GlassTextArea), findsNothing);
      expect(find.text('添加文件'), findsNothing);
    }
  });

  testWidgets('右键菜单仅展示适用操作，删除仍需确认', (tester) async {
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'https://example.com/item.zip');
    final task = DownloadTask(key: key, savePath: '/Downloads', rootName: 'item.zip', isDirectory: false);
    TaskManager.instance.addTask(task);
    addTearDown(() => TaskManager.instance.removeTask(key));
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    final row = find.text('item.zip');
    for (final status in [TaskStatus.paused, TaskStatus.error, TaskStatus.downloading, TaskStatus.completed]) {
      task.taskStatus = status;
      await tester.pumpAndSettle();
      await tester.tap(row, buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.text('暂停下载'), status == TaskStatus.downloading ? findsOneWidget : findsNothing);
      final canResume = [TaskStatus.paused, TaskStatus.error].contains(status);
      expect(find.text('继续下载'), canResume ? findsOneWidget : findsNothing);
      expect(find.text('复制下载链接'), findsOneWidget);
      expect(find.text(status == TaskStatus.completed ? '打开文件' : '查看任务文件'), findsOneWidget);
      expect(find.text('实时速度'), findsNothing);
      if (status == TaskStatus.completed) {
        await tester.tap(find.text('删除任务'));
        await tester.pumpAndSettle();
        expect(find.text('同时删除文件'), findsOneWidget);
        await tester.tap(find.text('取消'));
      } else {
        await tester.tapAt(const Offset(20, 380));
      }
      await tester.pumpAndSettle();
      expect(find.byType(GlassContextMenuAction), findsNothing);
      expect(TaskManager.instance[key], same(task));
    }
  });

  testWidgets('桌面删除任务默认保留文件，支持 Esc 取消', (tester) async {
    await tester.pumpWidget(const CupertinoApp(home: Text('demo')));
    final context = tester.element(find.text('demo'));
    for (final cancel in [true, false]) {
      final response = confirmDesktopTaskDeletion(context, 2);
      await tester.pumpAndSettle();
      expect(find.text('删除任务'), findsOneWidget);
      expect(find.byType(CupertinoCheckbox), findsNothing);
      final deletion = find.text('删除 2 项');
      final button = tester.widget<GlassButton>(find.widgetWithText(GlassButton, '删除 2 项'));
      expect(button.tintColor, isNull);
      expect(button.style, tester.widget<GlassButton>(find.widgetWithText(GlassButton, '取消')).style);
      expect(tester.widget<Text>(deletion).style?.color, CupertinoColors.systemRed.resolveFrom(context));
      if (cancel) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.tap(find.text('删除 2 项'));
      }
      await tester.pumpAndSettle();
      expect(await response, cancel ? null : false);
    }
  });

  testWidgets('底栏区分正在传输和解析，只有解析时隐藏速度', (tester) async {
    for (final status in [TaskStatus.resolving, TaskStatus.paused, TaskStatus.downloading]) {
      final key = TaskKey(clientId: 'test', keyType: kKeyTypeLocal, naturalKey: status.name);
      TaskManager.instance.addTask(
        DownloadTask(key: key, savePath: '/Downloads', rootName: status.name, totalSize: 100)..taskStatus = status,
      );
      addTearDown(() => TaskManager.instance.removeTask(key));
    }
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.pumpAndSettle();
    final summary = find.text('1 个传输中 · 1 个解析中');
    expect(summary, findsOneWidget);
    final footer = find.ancestor(of: summary, matching: find.byType(AdaptiveGlass)).first;
    final clock = find.descendant(of: footer, matching: find.byIcon(CupertinoIcons.clock));
    expect(tester.getCenter(clock).dy, closeTo(tester.getCenter(summary).dy, 1));
    TaskManager.instance.removeTask(const TaskKey(clientId: 'test', keyType: kKeyTypeLocal, naturalKey: 'downloading'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.ancestor(of: find.text('1 个任务正在解析'), matching: find.byType(AdaptiveGlass)).first,
        matching: find.byIcon(CupertinoIcons.clock),
      ),
      findsNothing,
    );
    final label = find.text('1 个任务正在解析');
    for (final metric in ['下载', '上传', '预计剩余']) {
      expect(find.text(metric), findsNothing);
    }
    final row = find.ancestor(of: label, matching: find.byType(Row)).first;
    final dot = find.descendant(of: row, matching: find.byIcon(CupertinoIcons.circle_fill));
    expect(tester.widget<Icon>(dot).color, AppColors(tester.element(label)).success);
  });

  testWidgets('已完成任务继续分享时汇总上传速度，归零后退出传输计数', (tester) async {
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeBt, naturalKey: 'seed');
    final task = DownloadTask(
      key: key,
      savePath: '/Downloads',
      rootName: 'seed',
      taskStatus: TaskStatus.completed,
      uploadRate: 2048,
    );
    TaskManager.instance.addTask(task);
    addTearDown(() => TaskManager.instance.removeTask(key));
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.pumpAndSettle();
    expect(find.text('1 个任务正在传输'), findsOneWidget);
    expect(find.text('2.0 KB/s'), findsOneWidget);
    task.uploadRate = 0;
    await tester.pumpAndSettle();
    expect(find.text('暂无传输任务'), findsOneWidget);
    expect(find.text('2.0 KB/s'), findsNothing);
  });

  testWidgets('任务进度变化时，不重建桌面操作按钮和底部玻璃', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    void insertTask(int i) {
      final key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'https://example.com/$i.zip');
      TaskManager.instance.addTask(
        DownloadTask(key: key, savePath: '/Downloads', rootName: 'file$i.zip')..taskStatus = TaskStatus.paused,
      );
      addTearDown(() => TaskManager.instance.removeTask(key));
    }

    insertTask(0);
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.pumpAndSettle();
    for (var i = 1; i < 10; i++) {
      insertTask(i);
    }
    await tester.pumpAndSettle();
    expect(find.byIcon(CupertinoIcons.cloud_download), findsNWidgets(10));
    expect(find.byIcon(CupertinoIcons.trash), findsNWidgets(10));
    final footer = find.ancestor(of: find.text('暂无传输任务'), matching: find.byType(AdaptiveGlass)).first;
    final glass = tester.widget<AdaptiveGlass>(footer);
    for (final metric in ['下载', '上传', '预计剩余']) {
      expect(find.descendant(of: footer, matching: find.text(metric)), findsNothing);
    }
    final action = tester.widget<Icon>(find.byIcon(CupertinoIcons.cloud_download).first);
    TaskManager.instance.tasks.first.progress = .42;
    await tester.pump();
    expect(find.text('42.0%'), findsOneWidget);
    expect(find.textContaining('预计 '), findsNothing);
    expect(tester.widget<Icon>(find.byIcon(CupertinoIcons.cloud_download).first), same(action));
    expect(tester.widget<AdaptiveGlass>(footer), same(glass));
  });

  testWidgets('悬停整行高亮，移出恢复，选中底色优先并复用行内容', (tester) async {
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'https://example.com/hover.zip');
    TaskManager.instance.addTask(DownloadTask(key: key, savePath: '/Downloads', rootName: 'hover.zip'));
    addTearDown(() => TaskManager.instance.removeTask(key));
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.pumpAndSettle();
    final row = find.byType(DesktopHoverRow);
    final background = find.descendant(of: row, matching: find.byType(DecoratedBox)).first;
    Color? fill() => (tester.widget<DecoratedBox>(background).decoration as BoxDecoration).color;
    final colors = AppColors(tester.element(row));
    final name = find.text('hover.zip');
    expect(tester.getSize(row).height, 56);
    final checkbox = find.byType(CupertinoCheckbox).last;
    expect(tester.getSize(checkbox), const Size(32, 56));
    expect(tester.getTopLeft(checkbox).dx - tester.getTopLeft(row).dx, 12);
    final original = tester.widget<Text>(name);
    expect(fill(), isNull);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    for (final target in [name, find.byIcon(CupertinoIcons.trash)]) {
      await mouse.moveTo(tester.getCenter(target));
      await tester.pump();
      expect(fill(), colors.label.withValues(alpha: .06));
      expect(tester.widget<Text>(name), same(original));
    }
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(fill(), isNull);
    await tester.tap(find.byType(CupertinoCheckbox).last);
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(name));
    await tester.pump();
    expect(fill(), colors.selectedControl);
    await mouse.removePointer();
  });

  testWidgets('桌面任务操作仅显示平面图标，悬停一秒提示当前操作', (tester) async {
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'https://example.com/paused.zip');
    TaskManager.instance.addTask(
      DownloadTask(key: key, savePath: '/Downloads', rootName: 'paused.zip', totalSize: 100)
        ..taskStatus = TaskStatus.paused,
    );
    addTearDown(() => TaskManager.instance.removeTask(key));
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    for (final (icon, label) in [
      (CupertinoIcons.cloud_download, '继续下载'),
      (CupertinoIcons.trash, '删除任务'),
      (CupertinoIcons.pause, '暂停下载'),
    ]) {
      if (icon == CupertinoIcons.pause) {
        TaskManager.instance[key]!.taskStatus = TaskStatus.downloading;
        await tester.pumpAndSettle();
      }
      final target = find.byIcon(icon);
      final button = find.ancestor(of: target, matching: find.byType(CupertinoButton)).first;
      expect(tester.getSize(button), const Size.square(34));
      expect(tester.widget<CupertinoButton>(button).mouseCursor, SystemMouseCursors.click);
      final background = find.ancestor(of: target, matching: find.byType(AnimatedContainer)).first;
      double alpha() => (tester.widget<AnimatedContainer>(background).decoration! as BoxDecoration).color!.a;
      expect(alpha(), 0);
      final normal = tester.widget<Icon>(target).color;
      await mouse.moveTo(tester.getCenter(target));
      await tester.pump(const Duration(milliseconds: 999));
      expect(alpha(), closeTo(.10, .001));
      expect(tester.widget<Icon>(target).color, isNot(normal));
      expect(find.text(label), findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      final tip = tester.getRect(find.text(label));
      expect(tip.bottom, lessThan(tester.getTopLeft(target).dy));
      if (icon == CupertinoIcons.cloud_download) {
        expect(tip.center.dx, closeTo(tester.getCenter(target).dx, .5));
      }
      expect(tip.right, lessThanOrEqualTo(tester.getSize(find.byType(HomePage)).width - 20));
      await mouse.moveTo(Offset.zero);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(alpha(), 0);
      expect(tester.widget<Icon>(target).color, normal);
    }
    await mouse.removePointer();
  });

  testWidgets('桌面操作列直接打开删除确认，取消保留任务', (tester) async {
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'https://example.com/demo.zip');
    TaskManager.instance.addTask(DownloadTask(key: key, savePath: '/Downloads', rootName: 'demo.zip', totalSize: 100));
    addTearDown(() => TaskManager.instance.removeTask(key));
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.pumpAndSettle();
    expect(find.byIcon(CupertinoIcons.pause), findsOneWidget);
    await tester.tap(find.byIcon(CupertinoIcons.trash));
    await tester.pumpAndSettle();
    expect(find.text('删除任务'), findsOneWidget);
    expect(find.text('demo.zip'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('demo.zip'), findsOneWidget);
  });

  testWidgets('删除请求失败时保留任务并显示错误', (tester) async {
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'https://example.com/retained.zip');
    final task = DownloadTask(key: key, savePath: '/Downloads', rootName: 'retained.zip');
    TaskManager.instance.addTask(task);
    addTearDown(() => TaskManager.instance.removeTask(key));
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.trash));
    await tester.pumpAndSettle();
    // 没有连接引擎。HTTP 层返回失败时，列表不得先行移除任务。
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('1 项任务删除失败'), findsOneWidget);
    expect(TaskManager.instance[key], same(task));
    expect(find.text('retained.zip'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('已完成任务的文件夹按钮分别打开文件和目录', (tester) async {
    final base = p.absolute('Downloads', '测试 (1)');
    const channel = MethodChannel('leopard/storage');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'https://example.com/done.zip');
    TaskManager.instance.addTask(
      DownloadTask(key: key, savePath: base, rootName: 'done.zip', isDirectory: false)
        ..taskStatus = TaskStatus.completed,
    );
    addTearDown(() => TaskManager.instance.removeTask(key));
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.folder).last);
    await tester.pumpAndSettle();
    expect(calls.single.method, 'openFile');
    expect(calls.single.arguments, p.join(base, 'done.zip'));
    TaskManager.instance.removeTask(key);
    const folderKey = TaskKey(clientId: 'test', keyType: kKeyTypeBt, naturalKey: 'folder');
    TaskManager.instance.addTask(
      DownloadTask(key: folderKey, savePath: base, rootName: '测试', isDirectory: true)
        ..taskStatus = TaskStatus.completed,
    );
    addTearDown(() => TaskManager.instance.removeTask(folderKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.folder).last);
    await tester.pumpAndSettle();
    expect(calls.last.method, 'openFolder');
    expect(calls.last.arguments, p.join(base, '测试'));
    expect(find.text('实时速度'), findsNothing);
  }, skip: Platform.isLinux);

  testWidgets('已完成任务只显示总大小和完成状态', (tester) async {
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeLocal, naturalKey: 'completed');
    TaskManager.instance.addTask(
      DownloadTask(key: key, savePath: '/Downloads', rootName: 'done.zip', totalSize: 100, totalDone: 100, progress: 1)
        ..taskStatus = TaskStatus.completed,
    );
    addTearDown(() => TaskManager.instance.removeTask(key));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpWidget(const CupertinoApp(home: HomePage()));
    await tester.pumpAndSettle();
    expect(find.text('100 B'), findsOneWidget);
    expect(find.text('100%'), findsNothing);
    expect(find.byType(CupertinoLinearActivityIndicator), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('桌面任务页 $brightness 支持详情展开与窗口缩放', (tester) async {
      const key = TaskKey(clientId: 'test', keyType: kKeyTypeLocal, naturalKey: 'demo');
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        CupertinoApp(
          theme: CupertinoThemeData(brightness: brightness),
          home: const HomePage(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('暂无传输任务'), findsOneWidget);
      final statusLeft = tester.getTopLeft(find.text('暂无传输任务')).dx;
      expect(find.text('—'), findsNothing);
      expect(find.text('可用 —'), findsOneWidget);
      expect(find.text('预计剩余'), findsNothing);
      TaskManager.instance.addTask(
        DownloadTask(
          key: key,
          savePath: '/Downloads',
          rootName: 'demo.zip',
          totalSize: 100,
          totalDone: 64,
          downloadRate: 1024,
          progress: .64,
        ),
      );
      addTearDown(() => TaskManager.instance.removeTask(key));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('1 个任务正在传输')).dx, statusLeft);
      for (final metric in ['下载', '上传', '预计剩余', '可用空间']) {
        expect(find.text(metric), findsOneWidget);
        expect(tester.getCenter(find.text(metric)).dy, closeTo(tester.getCenter(find.text('1 个任务正在传输')).dy, 1));
      }
      for (final label in ['全部 1', '下载中 1']) {
        final text = find.text(label);
        expect(text, findsOneWidget);
        final paragraph = find.descendant(of: text, matching: find.byType(RichText));
        expect(tester.renderObject<RenderParagraph>(paragraph).didExceedMaxLines, isFalse, reason: label);
      }
      final search = find.byType(GlassTextField).first;
      expect(tester.widget<GlassTextField>(search).quality, GlassQuality.premium);
      final group = GlassBackdropGroup.keyOf(tester.element(search));
      expect(group, isNotNull);
      for (final label in ['全部暂停', '全部开始', '添加任务']) {
        final button = find.ancestor(of: find.text(label), matching: find.byType(GlassButton));
        expect(tester.widget<GlassButton>(button).quality, GlassQuality.premium);
        expect(GlassBackdropGroup.keyOf(tester.element(button)), same(group));
      }
      expect(GlassBackdropGroup.keyOf(tester.element(find.text('按时间排序'))), same(group));
      expect(GlassBackdropGroup.keyOf(tester.element(find.text('1 个任务正在传输'))), same(group));
      await tester.tap(find.text('添加任务'));
      await tester.pumpAndSettle();
      expect(find.text('添加链接'), findsOneWidget);
      expect(find.text('添加文件'), findsOneWidget);
      await tester.tap(find.text('添加链接'));
      await tester.pumpAndSettle();
      expect(find.text('已识别 0 个链接'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      for (final label in ['任务名称', '大小', '状态', '操作']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('下载速度'), findsNothing);
      expect(tester.getCenter(find.text('大小')).dx, tester.getCenter(find.text('100 B')).dx);
      expect(find.text('1.0 KB/s'), findsWidgets);
      expect(find.text('预计 0秒'), findsOneWidget);
      expect(tester.getCenter(find.text('下载中')).dy, tester.getCenter(find.text('demo.zip')).dy);
      expect(tester.widget<Text>(find.text('demo.zip')).style?.fontSize, 14);
      final title = tester.widget<Text>(find.text('demo.zip'));
      TaskManager.instance.tasks.single.downloadRate = 0;
      await tester.pump();
      expect(tester.widget<Text>(find.text('demo.zip')), same(title));
      final track = find.byType(CupertinoLinearActivityIndicator);
      expect(find.byType(GlassProgressIndicator), findsNothing);
      expect(tester.widget<CupertinoLinearActivityIndicator>(track).progress, .64);
      final percent = find.text('64.0%');
      expect(tester.getCenter(track).dy, closeTo(tester.getCenter(percent).dy, .5));
      expect(tester.getTopRight(percent).dx, lessThan(tester.getTopLeft(track).dx));
      expect(tester.getCenter(find.text('预计 --')).dy, greaterThan(tester.getCenter(track).dy));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer();
      await mouse.moveTo(tester.getCenter(find.text('demo.zip')));
      await tester.pump(const Duration(milliseconds: 999));
      expect(find.text('demo.zip'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('demo.zip'), findsNWidgets(2));
      final name = tester.getRect(find.text('demo.zip').first);
      final tooltip = tester.getRect(
        find.ancestor(of: find.text('demo.zip').last, matching: find.byType(Container)).first,
      );
      expect(tooltip.left, closeTo(name.left, .5));
      expect(tooltip.top, greaterThan(name.bottom));
      await mouse.removePointer();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('demo.zip'));
      await tester.pumpAndSettle();
      expect(find.text('实时速度'), findsOneWidget);
      for (final size in [const Size(800, 600), const Size(540, 500), const Size(600, 500), const Size(660, 400)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('大小'), findsWidgets);
        expect(find.text('64 B'), findsOneWidget);
      }
      await tester.tap(find.byIcon(CupertinoIcons.xmark).last);
      await tester.pumpAndSettle();
      expect(find.text('实时速度'), findsNothing);
      expect(find.text('已暂停'), findsOneWidget);
      expect(find.text('已暂停 0'), findsNothing);
      await tester.tap(find.text('下载中 1'));
      await tester.pumpAndSettle();
      TaskManager.instance.removeTask(key);
      await tester.pump();
      for (final label in ['全部', '下载中', '已暂停', '已完成']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('暂无任务'), findsOneWidget);
    });
  }
}
