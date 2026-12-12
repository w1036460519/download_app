import 'package:download_app/download_compact_page.dart';
import 'package:download_app/download_task.dart';
import 'package:download_app/task_manager.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:download_app/components/file_list_row.dart';
import 'package:download_app/components/file_segment_bar.dart';
import 'package:download_app/components/file_operations.dart';
import 'package:download_app/engine/models/task_file.dart';
import 'package:download_app/torrent_file_page.dart';
import 'package:download_app/utils/format_util.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
    final fill = find.descendant(of: bar, matching: find.byType(ColoredBox)).last;
    await show(976);
    expect(tester.getSize(fill).width, closeTo(244, 0.01));
    expect(tester.getTopLeft(fill).dx, tester.getTopLeft(bar).dx);
    await show(500);
    expect(tester.getSize(fill).width, 125);
    await show(500, const [FileSegment(start: 500, end: 999, status: FileSegmentStatus.downloaded)]);
    expect(tester.getTopLeft(fill).dx, tester.getTopLeft(bar).dx + 125);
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
