import 'package:flutter_svg/flutter_svg.dart';

import 'dart:io';

import 'package:download_app/settings_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/engine/download_task_handler.dart';
import 'package:download_app/engine/models/task_file.dart';
import 'package:download_app/pages/desktop/add_file_dialog.dart';
import 'package:download_app/pages/desktop/add_link_dialog.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' show GlassTextArea;

class _Handler extends Fake implements DownloadTaskHandler {
  _Handler({
    this.files = const [
      TaskFile(fileIndex: 2, name: 'a.mp4', path: 'root/demo/a.mp4', totalSize: 100),
      TaskFile(fileIndex: 7, name: 'b.jpg', path: 'root/demo/b.jpg', totalSize: 50),
    ],
  });
  final List<TaskFile> files;

  @override
  Future<({List<int>? bytes, String fileFingerprint, String name, List<TaskFile> files})?> prepareTorrentFile(
    String path,
  ) async => (bytes: null, fileFingerprint: 'sample', name: '风光合集', files: files);
}

void main() {
  testWidgets('桌面添加链接输入框聚焦时 Esc 关闭弹窗，重新打开不保留磁力链接', (tester) async {
    await tester.pumpWidget(
      CupertinoApp(
        home: Builder(
          builder: (context) =>
              CupertinoButton(onPressed: () => DesktopLinkDialog.show(context), child: const Text('打开')),
        ),
      ),
    );
    for (final value in ['magnet:?xt=urn:btih:test', '']) {
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final field = find.byType(GlassTextArea);
      expect(tester.widget<GlassTextArea>(field).controller!.text, isEmpty);
      if (value.isNotEmpty) {
        await tester.enterText(field, value);
        await tester.pumpAndSettle();
        expect(find.text('添加 1 个任务'), findsOneWidget);
      }
      expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(DesktopLinkDialog), findsNothing);
      expect(find.text('打开').hitTestable(), findsOneWidget);
    }
  });

  testWidgets('小窗口中加高的链接输入框仍能滚动到提交按钮', (tester) async {
    await tester.binding.setSurfaceSize(const Size(480, 300));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const CupertinoApp(home: DesktopLinkDialog()));
    final field = find.byType(GlassTextArea);
    expect(tester.widget<GlassTextArea>(field).minLines, 8);
    expect(tester.widget<GlassTextArea>(field).maxLines, 9);
    await tester.enterText(field, List.generate(10, (i) => 'https://example.com/$i').join('\n'));
    await tester.pumpAndSettle();
    final submit = find.text('添加 10 个任务');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    expect(submit.hitTestable(), findsOneWidget);
  });

  testWidgets('链接去重和数量上限', (tester) async {
    await tester.pumpWidget(const CupertinoApp(home: DesktopLinkDialog()));
    final field = find.byType(GlassTextArea);
    expect(tester.getSize(field).width, lessThan(480));
    expect(find.text('取消'), findsNothing);
    expect(find.text('0 / 50'), findsNothing);
    expect(find.text('已识别 0 个链接'), findsOneWidget);
    await tester.enterText(field, 'magnet:?xt=urn:btih:0123456789012345678901234567890123456789');
    await tester.pump();
    expect(find.textContaining('磁链缺少来源'), findsOneWidget);
    await tester.enterText(field, Uri.encodeComponent('magnet:?xt=urn:btih:test'));
    await tester.pump();
    expect(find.text('添加 1 个任务'), findsOneWidget);
    await tester.enterText(field, 'https://example.test/x');
    await tester.pump();
    expect(find.textContaining('磁链缺少来源'), findsNothing);
    final area = tester.widget<GlassTextArea>(field);
    expect(area.textStyle?.fontSize, 13);
    expect(area.placeholderStyle?.fontSize, area.textStyle?.fontSize);
    expect(area.placeholderStyle?.height, area.textStyle?.height);
    await tester.enterText(field, 'https://example.com/a\nhttps://example.com/a\nmagnet:?xt=urn:btih:test');
    await tester.pump();
    final count = find.text('已识别 2 个链接');
    final submit = find.text('添加 2 个任务');
    expect(find.text('2 / 50'), findsNothing);
    expect(tester.getCenter(count).dy, closeTo(tester.getCenter(submit).dy, 1));
    expect(tester.getTopRight(count).dx, lessThan(tester.getTopLeft(submit).dx));
    final original = tester.widget<GlassTextArea>(field);
    await tester.enterText(field, 'https://example.com/b\nhttps://example.com/c');
    await tester.pump();
    expect(tester.widget<GlassTextArea>(field), same(original));
    await tester.enterText(field, List.generate(51, (i) => 'https://example.com/$i').join('\n'));
    await tester.pump();
    expect(find.text('一次最多添加 50 个链接'), findsOneWidget);
  });
  testWidgets('按保存位置查询可用容量，已选统计显示在容量上方', (tester) async {
    final dir = await tester.runAsync(() => Directory.systemTemp.createTemp('selected-drive-'));
    addTearDown(() => dir!.delete(recursive: true));
    final messenger = tester.binding.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    const disk = MethodChannel('leopard/disk_space');
    messenger.setMockMethodCallHandler(paths, (_) async => dir!.path);
    messenger.setMockMethodCallHandler(disk, (call) async {
      expect(call.method, 'availableBytes');
      expect(call.arguments, dir!.path);
      return 1024;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      messenger.setMockMethodCallHandler(disk, null);
    });
    await tester.runAsync(SettingsManager.instance.resolveDownloadPath);
    await tester.pumpWidget(
      CupertinoApp(
        home: DesktopFileDialog(source: XFile('demo.torrent'), handler: _Handler()),
      ),
    );
    await tester.pumpAndSettle();
    final selected = find.text('已选 2 项 · 150 B');
    final capacity = find.text('可用 1.0 KB');
    expect(find.byIcon(CupertinoIcons.doc), findsNothing);
    final capacityRow = find.ancestor(of: capacity, matching: find.byType(Row)).first;
    expect(find.descendant(of: capacityRow, matching: find.byType(SvgPicture)), findsOneWidget);
    expect(tester.widget<Text>(selected).style, tester.widget<Text>(capacity).style);
    expect(tester.getTopRight(selected).dx, tester.getTopRight(capacity).dx);
    expect(tester.getBottomLeft(selected).dy, lessThan(tester.getTopLeft(capacity).dy));
  });
  testWidgets('没有视频和图片时隐藏对应快捷项，取消勾选仍保留已有分类', (tester) async {
    final handler = _Handler(
      files: const [TaskFile(fileIndex: 0, name: 'notes.txt', path: 'notes.txt', totalSize: 100)],
    );
    await tester.pumpWidget(
      CupertinoApp(
        home: DesktopFileDialog(source: XFile('demo.torrent'), handler: handler),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('全选'), findsOneWidget);
    expect(find.text('视频'), findsNothing);
    expect(find.text('图片'), findsNothing);
    await tester.tap(find.text('其他'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已选 0 项'), findsOneWidget);
    expect(find.text('其他'), findsOneWidget);
  });
  testWidgets('种子目录折叠和分类选择互不影响', (tester) async {
    await tester.pumpWidget(
      CupertinoApp(
        home: DesktopFileDialog(source: XFile('demo.torrent'), handler: _Handler()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('已选 2 项'), findsOneWidget);
    expect(find.text('风光合集'), findsOneWidget);
    expect(find.text('root'), findsNothing);
    expect(find.text('添加文件'), findsNothing);
    expect(find.text('文件名称'), findsOneWidget);
    expect(find.text('大小'), findsOneWidget);
    expect(tester.getTopLeft(find.text('mp4')).dx, tester.getTopLeft(find.text('类型')).dx);
    expect(tester.getTopLeft(find.text('a.mp4')).dx - tester.getTopLeft(find.text('demo')).dx, 20);
    final checks = find.byType(CupertinoCheckbox);
    expect(tester.getTopLeft(checks.at(1)).dx - tester.getTopLeft(checks.first).dx, 20);
    expect(tester.getCenter(checks.at(2)).dy - tester.getCenter(checks.at(1)).dy, 28);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(find.text('a.mp4')));
    await tester.pump(const Duration(milliseconds: 999));
    expect(find.text('root/demo/a.mp4'), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('root/demo/a.mp4'), findsOneWidget);
    final file = tester.getRect(find.text('a.mp4'));
    final tooltip = tester.getRect(
      find.ancestor(of: find.text('root/demo/a.mp4'), matching: find.byType(Container)).first,
    );
    expect(tooltip.left, closeTo(file.left, .5));
    expect(tooltip.top, greaterThan(file.bottom));
    await mouse.removePointer();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('root/demo/a.mp4'), findsNothing);
    await tester.tap(find.text('demo'));
    await tester.pumpAndSettle();
    expect(find.text('a.mp4'), findsNothing);
    final all = find.byType(CupertinoCheckbox).at(1);
    expect(tester.widget<CupertinoCheckbox>(all).value, isTrue);
    expect(find.text('其他'), findsNothing);
    await tester.tap(find.text('视频'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已选 1 项'), findsOneWidget);
    expect(tester.widget<CupertinoCheckbox>(all).value, isNull);
    await tester.tap(find.text('图片'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已选 0 项'), findsOneWidget);
    expect(tester.widget<CupertinoCheckbox>(all).value, isFalse);
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(find.textContaining('已选 2 项'), findsOneWidget);
  });
}
