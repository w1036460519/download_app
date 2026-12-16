import 'package:download_app/download_compact_page.dart';
import 'package:download_app/download_task.dart';
import 'package:download_app/engine/models/dw_result.dart';
import 'package:download_app/task_status.dart';
import 'package:download_app/file_compact_page.dart';
import 'package:download_app/task_manager.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:download_app/components/file_list_row.dart';
import 'package:download_app/components/file_segment_bar.dart';
import 'package:download_app/components/file_operations.dart';
import 'package:download_app/components/local_image_viewer.dart';
import 'package:download_app/engine/models/task_file.dart';
import 'package:download_app/torrent_file_page.dart';
import 'package:download_app/utils/format_util.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show SystemChrome;
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final page in [const DownloadCompactPage(), const FileCompactPage(directory: '')]) {
    testWidgets('${page.runtimeType} 收起键盘后仍能取消搜索，返回也清空关键词', (tester) async {
      await tester.pumpWidget(CupertinoApp(home: page));
      final search = find.byType(GlassSearchBar);
      for (final back in [false, true, false]) {
        await tester.tap(find.byIcon(CupertinoIcons.search));
        await tester.pumpAndSettle();
        expect(tester.widget<GlassSearchBar>(search).controller!.text, isEmpty);
        await tester.enterText(search, 'test');
        await tester.pump();
        if (back) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pumpAndSettle();
          expect(tester.widget<GlassSearchBar>(search).focusNode!.hasFocus, isFalse);
          await tester.tap(find.descendant(of: search, matching: find.byIcon(CupertinoIcons.xmark)));
        }
        await tester.pumpAndSettle();
        expect(search, findsNothing);
      }
    });
  }

  testWidgets('从文件页打开图片时沿用搜索结果和排序，多选时仅切换勾选', (tester) async {
    TaskFile photo(String name) =>
        TaskFile(fileIndex: -1, name: name, path: name, fullPath: '/Downloads/$name', totalSize: 48);
    final files = [photo('river-b.JPG'), photo('mountain.png'), photo('river-a.png')];
    await tester.pumpWidget(
      CupertinoApp(
        theme: const CupertinoThemeData(brightness: Brightness.light),
        home: FileCompactPage(
          directory: '/Downloads',
          readFiles: (_) => DwResult(code: 0, data: files),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final entry = find.byKey(const ValueKey('/Downloads/river-b.JPG'));
    await tester.longPress(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pump();
    expect(find.byType(LocalImageViewer), findsNothing);
    expect(find.text('已选 0 项'), findsOneWidget);
    await tester.tap(find.byIcon(CupertinoIcons.xmark).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(GlassSearchBar), 'river');
    await tester.pump();
    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final viewer = tester.widget<LocalImageViewer>(find.byType(LocalImageViewer));
    expect(viewer.files.map((file) => file.name), ['river-a.png', 'river-b.JPG']);
    expect(viewer.initialIndex, 1);
    expect(SystemChrome.latestStyle?.statusBarBrightness, Brightness.dark);
    await tester.tap(find.descendant(of: find.byType(LocalImageViewer), matching: find.byIcon(CupertinoIcons.xmark)));
    await tester.pumpAndSettle();
    expect(find.byType(LocalImageViewer), findsNothing);
    expect(SystemChrome.latestStyle?.statusBarBrightness, Brightness.light);
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.dark);
    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(SystemChrome.latestStyle?.statusBarBrightness, Brightness.dark);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(LocalImageViewer), findsNothing);
    expect(SystemChrome.latestStyle?.statusBarBrightness, Brightness.light);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('按已写入字节截断百分比', () {
    expect(FormatUtil.fileProgress(99999, 100000), '99.9%');
    expect(FormatUtil.fileProgress(29, 100), '29.0%');
    expect(FormatUtil.fileProgress(100, 100), '100.0%');
    expect(FormatUtil.fileProgress(0, 0), '--');
    expect(FormatUtil.fileProgress(1 << 60, 1 << 61), '50.0%');
  });

  testWidgets('无区间的文件按下载比例填充，有区间时保留实际位置', (tester) async {
    Future<void> show(int done, [List<FileSegment> segments = const []]) => tester.pumpWidget(
      CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 250,
            child: FileSegmentBar(
              file: TaskFile(
                fileIndex: 0,
                name: 'a.mp4',
                path: 'a.mp4',
                totalSize: 1000,
                totalDone: done,
                segments: segments,
              ),
            ),
          ),
        ),
      ),
    );
    final bar = find.byType(FileSegmentBar);
    final linear = find.descendant(of: bar, matching: find.byType(CupertinoLinearActivityIndicator));
    await show(976);
    expect(tester.getSize(linear), const Size(250, 4));
    expect(tester.widget<CupertinoLinearActivityIndicator>(linear).progress, .976);
    await show(500);
    expect(tester.widget<CupertinoLinearActivityIndicator>(linear).progress, .5);
    await show(500, const [
      FileSegment(start: 500, end: 999, status: FileSegmentStatus.downloaded),
      FileSegment(start: -1, end: 99, status: FileSegmentStatus.failed),
      FileSegment(start: 100, end: 499, status: FileSegmentStatus.notDownloaded),
    ]);
    expect(linear, findsNothing);
    expect(
      find.descendant(of: bar, matching: find.byType(CustomPaint)),
      paints
        ..rect(rect: const Rect.fromLTRB(0, 0, 250, 4))
        ..rect(rect: const Rect.fromLTRB(125, 0, 250, 4))
        ..rect(rect: const Rect.fromLTRB(0, 0, 25, 4)),
    );
  });

  testWidgets('文件树保留展开状态，刷新后使用最新文件，分类限定目录勾选范围', (tester) async {
    TaskFile video(int done) =>
        TaskFile(fileIndex: 0, name: 'a.mp4', path: 'root/dir/a.mp4', totalSize: 100, totalDone: done);
    const image = TaskFile(fileIndex: 1, name: 'b.jpg', path: 'root/dir/b.jpg', totalSize: 200);
    Set<TaskFile> selection = {};
    Widget page(TaskFile file) => CupertinoApp(
      home: CupertinoPageScaffold(
        child: TorrentFilePage(
          files: [file, image],
          selected: {image},
          onSelectionChanged: (value) => selection = value,
        ),
      ),
    );
    await tester.pumpWidget(page(video(1)));
    expect(find.byType(FileListRow), findsOneWidget);
    await tester.tap(find.text('dir'));
    await tester.pumpAndSettle();
    expect(find.byType(FileListRow), findsNWidgets(3));
    final latest = video(50);
    await tester.pumpWidget(page(latest));
    expect(tester.widgetList<FileListRow>(find.byType(FileListRow)).elementAt(1).file, same(latest));
    tester.widget<FileOperations>(find.byType(FileOperations)).onCategoryChanged(FileCategory.video);
    await tester.pumpAndSettle();
    expect(find.byType(FileListRow), findsNWidgets(2));
    await tester.tap(find.byType(CupertinoCheckbox).first);
    await tester.pumpAndSettle();
    expect(selection, {image, latest});
    expect(find.byType(FileListRow), findsNWidgets(2));
  });

  testWidgets('更新下载进度时复用任务行，状态切换后更新操作按钮', (tester) async {
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'progress');
    final task = DownloadTask(key: key, savePath: '', rootName: 'demo.zip', totalSize: 100)
      ..taskStatus = TaskStatus.downloading;
    TaskManager.instance.addTask(task);
    addTearDown(() => TaskManager.instance.removeTask(key));
    await tester.pumpWidget(const CupertinoApp(home: DownloadCompactPage()));
    await tester.pumpAndSettle();
    final tile = find.byType(GlassListTile);
    final original = tester.widget<GlassListTile>(tile);
    final progress = find.byType(CupertinoLinearActivityIndicator);
    expect(find.byType(GlassProgressIndicator), findsNothing);
    expect(tester.widget<CupertinoLinearActivityIndicator>(progress).progress, 0);
    expect(find.byIcon(CupertinoIcons.pause_circle), findsOneWidget);
    final nav = tester.widget<GlassAppBar>(find.byType(GlassAppBar));
    // 覆盖运行状态每秒采样的同时，任务行连续收到进度和速率更新。
    for (var i = 1; i <= 30; i++) {
      task.applyUpdate((t) {
        t.progress = i / 100;
        t.totalDone = i;
        t.downloadRate = i * 1024;
      });
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.widget<CupertinoLinearActivityIndicator>(progress).progress, i / 100);
      expect(tester.widget<GlassListTile>(tile), same(original));
      expect(tester.widget<GlassAppBar>(find.byType(GlassAppBar)), same(nav));
    }
    final bar = tester.widget<CupertinoLinearActivityIndicator>(progress);
    task.applyUpdate((t) {
      t.uploadRate = 123;
      t.downloadRate = 4321;
    });
    await tester.pump();
    expect(tester.widget<CupertinoLinearActivityIndicator>(progress), same(bar));
    task.progress = 50;
    await tester.pump();
    expect(tester.widget<GlassListTile>(tile), same(original));
    expect(tester.widget<CupertinoLinearActivityIndicator>(progress).progress, .5);
    task.taskStatus = TaskStatus.paused;
    await tester.pump();
    expect(find.byIcon(CupertinoIcons.play_circle), findsOneWidget);
    task.progress = 1;
    await tester.pump();
    expect(tester.widget<CupertinoLinearActivityIndicator>(progress).progress, 1);
    task.taskStatus = TaskStatus.completed;
    await tester.pumpAndSettle();
    expect(find.text('demo.zip'), findsOneWidget);
    expect(find.text('● 完成'), findsOneWidget);
    expect(find.text('100 B'), findsOneWidget);
    expect(progress, findsNothing);
    task.progress = .99;
    await tester.pump();
    expect(progress, findsNothing);
    await tester.tap(find.text('已完成').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.text('demo.zip'), findsOneWidget);
  });

  testWidgets('文件进度只刷新对应行，增删文件时同步刷新列表', (tester) async {
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'item');
    final task = DownloadTask(key: key, savePath: '/Downloads', rootName: 'item.zip', totalSize: 100, totalDone: 10);
    TaskManager.instance.addTask(task);
    addTearDown(() => TaskManager.instance.removeTask(key));
    bool includeTask = true;
    DwResult<List<TaskFile>> read(String path) => DwResult(
      code: 0,
      data: [
        if (includeTask)
          TaskFile(
            fileIndex: 0,
            name: 'item.zip',
            path: 'item.zip',
            fullPath: '/Downloads/item.zip',
            taskId: 'item',
            totalSize: 100,
            totalDone: task.totalDone,
            modifiedAtMs: task.totalDone,
          ),
        const TaskFile(fileIndex: 1, name: 'b.zip', path: 'b.zip', fullPath: '/Downloads/b.zip', totalSize: 6),
      ],
    );
    await tester.pumpWidget(
      CupertinoApp(
        home: FileCompactPage(directory: '/Downloads', readFiles: read),
      ),
    );
    await tester.pumpAndSettle();
    final bar = find.byType(GlassAppBar);
    final original = tester.widget<GlassAppBar>(bar);
    final other = find.descendant(
      of: find.byKey(const ValueKey('/Downloads/b.zip')),
      matching: find.byType(GlassListTile),
    );
    final untouched = tester.widget<GlassListTile>(other);
    expect(find.text('10.0%'), findsOneWidget);
    task.totalDone = 50;
    await tester.pump(const Duration(milliseconds: 510));
    expect(find.text('50.0%'), findsOneWidget);
    expect(tester.widget<GlassAppBar>(bar), same(original));
    expect(tester.widget<GlassListTile>(other), same(untouched));
    includeTask = false;
    task.totalDone = 100;
    await tester.pump(const Duration(milliseconds: 510));
    expect(find.byType(GlassListTile), findsOneWidget);
    expect(find.byType(FileSegmentBar), findsNothing);
  });

  testWidgets('120Hz 下下载和文件行左滑显示删除按钮，不自动删除', (tester) async {
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'swipe');
    TaskManager.instance.addTask(DownloadTask(key: key, savePath: '', rootName: 'demo.zip'));
    addTearDown(() => TaskManager.instance.removeTask(key));
    for (final page in [
      const DownloadCompactPage(),
      FileCompactPage(
        directory: '/Downloads',
        readFiles: (_) => DwResult(
          code: 0,
          data: const [
            TaskFile(fileIndex: -1, name: 'demo.zip', path: 'demo.zip', fullPath: '/Downloads/demo.zip', totalSize: 48),
          ],
        ),
      ),
    ]) {
      await tester.pumpWidget(CupertinoApp(home: page));
      await tester.pumpAndSettle();
      final tile = find.byType(GlassListTile);
      expect(tester.widget<GlassListTile>(tile).allowsFullSwipe, isFalse);
      await tester.drag(tile, const Offset(-160, 0));
      await tester.pumpAndSettle(const Duration(microseconds: 8333));
      expect(find.byIcon(CupertinoIcons.trash).hitTestable(), findsOneWidget);
      expect(TaskManager.instance[key], isNotNull);
    }
  });

  testWidgets('任务行长按进入多选，点右侧取消勾选，多选禁用侧滑', (tester) async {
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'test');
    TaskManager.instance.addTask(DownloadTask(key: key, savePath: '', rootName: 'test.zip', totalSize: 100));
    addTearDown(() => TaskManager.instance.removeTask(key));
    await tester.pumpWidget(const CupertinoApp(home: DownloadCompactPage()));
    final tile = find.byType(GlassListTile);
    expect(tester.widget<GlassListTile>(tile).trailingSwipeActions, isNotEmpty);
    await tester.longPress(tile);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<GlassListTile>(tile).semanticsChecked, isTrue);
    expect(tester.widget<GlassListTile>(tile).trailingSwipeActions, isNull);
    await tester.tapAt(tester.getRect(tile).centerRight - const Offset(32, 0));
    await tester.pump();
    expect(tester.widget<GlassListTile>(tile).semanticsChecked, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
