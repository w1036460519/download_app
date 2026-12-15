import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/local_image_viewer.dart';
import 'package:download_app/components/middle_ellipsis_text.dart';
import 'package:download_app/components/viewer/image_viewport.dart';
import 'package:download_app/engine/models/task_file.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassButtonStyle, GlassIconButton, GlassIconButtonShape;

final _source = File('assets/qingqu_app_icon.png').absolute;
Finder get _mainImage => find.descendant(of: find.byType(PageView), matching: find.byType(RawImage));
(Rect, Rect) _imageBounds(WidgetTester tester) => (tester.getRect(find.byType(PageView)), tester.getRect(_mainImage));
Finder get _strip => find.byKey(const Key('viewer-thumbnails'));
Finder get _close => find.byIcon(CupertinoIcons.xmark);
Finder _thumbnail(int index) => find.byKey(ValueKey('viewer-thumbnail-$index'));
Finder get _rotationButton => find.byIcon(CupertinoIcons.rotate_left);

TaskFile _photo(String name, File file) =>
    TaskFile(fileIndex: -1, name: name, path: name, fullPath: file.path, totalSize: _source.lengthSync());

List<TaskFile> _photos() {
  final dir = Directory.systemTemp.createTempSync('viewer-test-');
  addTearDown(() => dir.deleteSync(recursive: true));
  return [_photo('a.png', _source), _photo('b.png', _source.copySync('${dir.path}/b.png'))];
}

// 文件 IO 和解码用真实时钟。加载提示会持续转动，不能直接等待所有动画结束。
Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 200 && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(finder, findsOneWidget);
}

Future<void> _animate(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump();
}

List<Rect> _firstImageHeader(WidgetTester tester) {
  expect(find.byIcon(CupertinoIcons.chevron_back), findsNothing);
  expect(find.byIcon(CupertinoIcons.rectangle_grid_3x2), findsNothing);
  expect(find.byIcon(CupertinoIcons.rectangle_grid_3x2_fill), findsNothing);
  expect(_close, findsOneWidget);
  final viewer = tester.getRect(find.byType(LocalImageViewer));
  expect(tester.getCenter(_close).dx, greaterThan(viewer.right - 64));
  expect(tester.getCenter(_close).dy, lessThan(viewer.top + 64));
  final count = find.text('1 / 2');
  expect(find.ancestor(of: count, matching: find.byType(CupertinoButton)), findsNothing);
  return [find.text('a.png'), find.textContaining(' × '), count, _close].map(tester.getRect).toList();
}

void _expectToolbarButtons(WidgetTester tester, {required bool first, required bool last}) {
  final buttons = tester.widgetList<GlassIconButton>(find.byType(GlassIconButton));
  expect(buttons.single.style, GlassButtonStyle.clear);
  expect(buttons.single.shape, GlassIconButtonShape.circle);
  expect(find.byIcon(CupertinoIcons.fullscreen), findsNothing);
  expect(find.byIcon(CupertinoIcons.fullscreen_exit), findsNothing);
  final toolbarY = tester.getCenter(_rotationButton).dy;
  expect(
    tester.getCenter(find.byIcon(CupertinoIcons.chevron_left)).dx,
    lessThan(tester.getCenter(find.byIcon(CupertinoIcons.minus)).dx),
  );
  expect(
    tester.getCenter(find.byIcon(CupertinoIcons.chevron_right)).dx,
    greaterThan(tester.getCenter(_rotationButton).dx),
  );
  for (final left in [true, false]) {
    final arrow = find.byIcon(left ? CupertinoIcons.chevron_left : CupertinoIcons.chevron_right);
    expect(arrow, findsOneWidget);
    expect(tester.getCenter(arrow).dy, closeTo(toolbarY, 1));
    final button = tester.widget<CupertinoButton>(find.ancestor(of: arrow, matching: find.byType(CupertinoButton)));
    expect(button.onPressed == null, left ? first : last);
  }
}

void main() {
  testWidgets('打开图片时保留原顺序并过滤重复、非图片和未下载完成的项', (tester) async {
    final files = _photos();
    final incomplete = TaskFile(
      fileIndex: 3,
      name: 'unfinished.jpg',
      path: 'unfinished.jpg',
      fullPath: '/downloads/unfinished.jpg',
      totalSize: 100,
      totalDone: 29,
      taskId: 'partial',
    );
    await tester.pumpWidget(const CupertinoApp(home: SizedBox.shrink()));
    final context = tester.element(find.byType(SizedBox).last);
    LocalImageViewer.open(context, incomplete, gallery: files);
    await _animate(tester);
    expect(find.textContaining('尚未下载完成'), findsOneWidget);
    expect(find.byType(LocalImageViewer), findsNothing);
    await tester.tap(find.text('好'));
    await _animate(tester);
    LocalImageViewer.open(
      context,
      files.last,
      gallery: [files.first, incomplete, _photo('demo.txt', File('/downloads/demo.txt')), ...files],
    );
    await _animate(tester);
    final viewer = tester.widget<LocalImageViewer>(find.byType(LocalImageViewer));
    expect(viewer.initialIndex, 1);
    expect(viewer.files, files);
    await _waitFor(tester, _mainImage);
  });

  test('超宽图片放大时锁住留白方向，达到最大倍率后只允许移动至图片边缘', () {
    const viewport = ImageViewport(Size(400, 300), Size(4000, 1000));
    expect(viewport.constrain(2, const Offset(500, 50)), (zoom: 2.0, offset: const Offset(200, 0)));
    expect(viewport.constrain(20, const Offset(-5000, 1000)), (zoom: 8.0, offset: const Offset(-1400, 250)));
    expect(viewport.constrain(.5, const Offset(50, 80)), ImageViewport.fit);
  });

  test('以触点为中心缩放，复位后偏移一并归零', () {
    const viewport = ImageViewport(Size(300, 300), Size(600, 600));
    const point = Offset(200, 180);
    final pose = viewport.transform(ImageViewport.fit, 2, point, point);
    expect(pose.offset, const Offset(-50, -30));
    expect(viewport.transform(pose, 1, point, point), ImageViewport.fit);
  });

  testWidgets('手机从靠后的图片打开时定位选中项，点击缩略图切换并复位缩放', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final files = List.generate(40, (i) => _photo('photo-$i.png', _source));
    await tester.pumpWidget(CupertinoApp(home: LocalImageViewer(files: files, initialIndex: 36, desktop: false)));
    await _animate(tester);
    await _waitFor(tester, _mainImage);
    expect(_strip, findsOneWidget);
    expect(_thumbnail(36).hitTestable(), findsOneWidget);
    expect(tester.widget<Semantics>(_thumbnail(36)).properties.selected, isTrue);
    expect(_thumbnail(0), findsNothing);

    await tester.tap(find.byIcon(CupertinoIcons.plus));
    await _animate(tester);
    expect(find.text('1.5×'), findsOneWidget);
    await tester.tap(_thumbnail(34));
    await _animate(tester);
    await _waitFor(tester, _mainImage);
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 34);
    expect(tester.widget<MiddleEllipsisText>(find.byType(MiddleEllipsisText)).text, 'photo-34.png');
    expect(find.text('1×'), findsOneWidget);
    expect(tester.widget<Semantics>(_thumbnail(34)).properties.selected, isTrue);
    expect(tester.widget<Semantics>(_thumbnail(36)).properties.selected, isFalse);
  });

  testWidgets('桌面滚轮单独浏览缩略图，点击远处的图片直接跳转', (tester) async {
    final files = List.generate(80, (i) => _photo('photo-$i.png', _source));
    await tester.pumpWidget(CupertinoApp(home: LocalImageViewer(files: files, initialIndex: 0, desktop: true)));
    await _waitFor(tester, _mainImage);
    final pages = tester.widget<PageView>(find.byType(PageView)).controller!;
    expect(_thumbnail(22), findsNothing);
    await tester.sendEventToBinding(
      PointerScrollEvent(position: tester.getCenter(_strip), scrollDelta: const Offset(0, 1320)),
    );
    await tester.pump();
    expect(_thumbnail(0), findsNothing);
    expect(_thumbnail(22).hitTestable(), findsOneWidget);
    expect(pages.page, 0);
    expect(find.text('1×'), findsOneWidget);
    await tester.tap(_thumbnail(22));
    await tester.pump();
    expect(pages.page, 22);
    await _animate(tester);
    await _waitFor(tester, _mainImage);
    expect(tester.widget<Semantics>(_thumbnail(22)).properties.selected, isTrue);
    expect(tester.getCenter(_thumbnail(22)).dx, closeTo(tester.getCenter(_strip).dx, 1));
  });

  testWidgets('手机横屏隐藏缩略图，保留工具栏翻页', (tester) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(CupertinoApp(home: LocalImageViewer(files: _photos(), initialIndex: 1, desktop: false)));
    await _waitFor(tester, _mainImage);
    expect(_strip, findsNothing);
    _expectToolbarButtons(tester, first: false, last: true);
    expect(find.text('b.png'), findsOneWidget);
  });

  testWidgets('窄屏手机工具栏翻页在首尾禁用对应方向', (tester) async {
    const size = Size(320, 640);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(CupertinoApp(home: LocalImageViewer(files: _photos(), initialIndex: 0, desktop: false)));
    await _waitFor(tester, _mainImage);
    final canvas = find.byType(PageView);
    final initialRect = tester.getRect(canvas);
    expect(_strip, findsOneWidget);
    _expectToolbarButtons(tester, first: true, last: false);
    await tester.tap(find.byIcon(CupertinoIcons.chevron_right));
    await _animate(tester);
    await _waitFor(tester, _mainImage);
    _expectToolbarButtons(tester, first: false, last: true);
    expect(tester.getRect(canvas), initialRect);
    expect(find.text('b.png'), findsOneWidget);
    expect(tester.widget<Semantics>(_thumbnail(1)).properties.selected, isTrue);
    await tester.tap(find.byIcon(CupertinoIcons.chevron_left));
    await _animate(tester);
    expect(find.text('a.png'), findsOneWidget);
    _expectToolbarButtons(tester, first: true, last: false);
  });

  testWidgets('桌面每次逆时针旋转90度，四次恢复原方向', (tester) async {
    await tester.pumpWidget(CupertinoApp(home: LocalImageViewer(files: _photos(), initialIndex: 0, desktop: true)));
    await _waitFor(tester, _mainImage);
    _expectToolbarButtons(tester, first: true, last: false);
    final header = _firstImageHeader(tester);
    for (final turns in [3, 2, 1, 0]) {
      await tester.tap(_rotationButton);
      await _animate(tester);
      final rotation = find.ancestor(of: _mainImage, matching: find.byType(RotatedBox)).first;
      expect(tester.widget<RotatedBox>(rotation).quarterTurns, turns);
      expect(_firstImageHeader(tester), header);
    }
    expect(_strip, findsOneWidget);
  });

  testWidgets('手机点一次右上角关闭按钮直接返回', (tester) async {
    await tester.pumpWidget(const CupertinoApp(home: SizedBox.shrink()));
    final files = _photos();
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push<void>(
          CupertinoPageRoute(builder: (_) => LocalImageViewer(files: files, initialIndex: 0, desktop: false)),
        );
    await _animate(tester);
    await _waitFor(tester, _mainImage);
    await tester.tap(_close);
    await _animate(tester);
    expect(find.byType(LocalImageViewer), findsNothing);
  });

  testWidgets('跨越适配倍率、放大和平移时复用关闭按钮', (tester) async {
    await tester.pumpWidget(CupertinoApp(home: LocalImageViewer(files: _photos(), initialIndex: 0, desktop: false)));
    await _waitFor(tester, _mainImage);
    await _animate(tester);
    List<GlassIconButton> buttons() => tester.widgetList<GlassIconButton>(find.byType(GlassIconButton)).toList();
    final original = buttons();
    expect(original, hasLength(1));
    await tester.tap(find.byIcon(CupertinoIcons.plus));
    await _animate(tester);
    expect(find.text('1.5×'), findsOneWidget);
    expect(buttons(), original);
    await tester.drag(find.byType(PageView), const Offset(-45, 0));
    await _animate(tester);
    expect(buttons(), original);
    await tester.tap(find.text('1.5×'));
    await _animate(tester);
    expect(find.text('1×'), findsOneWidget);
    expect(buttons(), original);
  });

  testWidgets('手机单击隐藏控件后图片不跳动，点原操作栏位置可恢复控件', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(CupertinoApp(home: LocalImageViewer(files: _photos(), initialIndex: 0, desktop: false)));
    await _waitFor(tester, _mainImage);
    final canvas = find.byType(PageView);
    for (final zoom in ['1×', '1.5×']) {
      if (zoom == '1.5×') {
        await tester.tap(find.byIcon(CupertinoIcons.plus));
        await _animate(tester);
        await tester.drag(canvas, const Offset(-45, 0));
        await _animate(tester);
      }
      final toolbar = tester.getCenter(find.text(zoom));
      final before = _imageBounds(tester);
      await tester.tap(canvas);
      await _animate(tester);
      expect(_close, findsNothing);
      expect(_strip, findsNothing);
      expect(_rotationButton, findsNothing);
      expect(_imageBounds(tester), before);

      await tester.tapAt(toolbar);
      await _animate(tester);
      expect(_close, findsOneWidget);
      expect(_strip, findsOneWidget);
      expect(find.text(zoom), findsOneWidget);
      expect(_imageBounds(tester), before);
    }
  });

  testWidgets('手机双击放大后拖动不翻页，恢复适配后可左右切换', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(CupertinoApp(home: LocalImageViewer(files: _photos(), initialIndex: 0, desktop: false)));
    await _waitFor(tester, _mainImage);
    final canvas = find.byType(PageView);
    Future<void> doubleTap() async {
      await tester.tap(canvas);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(canvas);
      await _animate(tester);
    }

    await doubleTap();
    expect(find.text('2.5×'), findsOneWidget);
    await tester.drag(canvas, const Offset(-280, 0));
    await _animate(tester);
    expect(find.text('a.png'), findsOneWidget);
    await doubleTap();
    expect(find.text('1×'), findsOneWidget);
    await tester.drag(canvas, const Offset(-280, 0));
    await _animate(tester);
    expect(find.text('b.png'), findsOneWidget);
    await _waitFor(tester, _mainImage);
  });

  testWidgets('手机双指横向张开能缩放，手势结束前后均不误切换图片', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(CupertinoApp(home: LocalImageViewer(files: _photos(), initialIndex: 0, desktop: false)));
    await _waitFor(tester, _mainImage);
    final canvas = find.byType(PageView);
    final center = tester.getCenter(canvas);
    final left = await tester.startGesture(center - const Offset(40, 0));
    final right = await tester.startGesture(center + const Offset(40, 0));
    for (var step = 0; step < 5; step++) {
      await left.moveBy(const Offset(-12, 0));
      await right.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await left.up();
    await right.up();
    await tester.pump();
    expect(find.text('1×'), findsNothing);
    expect(tester.widget<PageView>(canvas).physics, isA<NeverScrollableScrollPhysics>());
    await tester.drag(canvas, const Offset(-280, 0));
    await _animate(tester);
    expect(find.text('a.png'), findsOneWidget);
  });

  testWidgets('桌面按钮与键盘可缩放、旋转和翻页，Esc 关闭查看器', (tester) async {
    final files = _photos();
    await tester.pumpWidget(const CupertinoApp(home: SizedBox.shrink()));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push<void>(
      CupertinoPageRoute(builder: (_) => LocalImageViewer(files: files, initialIndex: 0, desktop: true)),
    );
    await _animate(tester);
    await _waitFor(tester, _mainImage);
    await tester.tap(find.byIcon(CupertinoIcons.plus));
    await _animate(tester);
    expect(find.text('1.5×'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
    await _animate(tester);
    expect(find.text('1×'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pump();
    final rotation = find.ancestor(of: _mainImage, matching: find.byType(RotatedBox)).first;
    expect(tester.widget<RotatedBox>(rotation).quarterTurns, 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _animate(tester);
    expect(find.text('b.png'), findsOneWidget);
    await _waitFor(tester, _mainImage);
    expect(tester.widget<RotatedBox>(rotation).quarterTurns, 0);
    expect(tester.widget<Semantics>(_thumbnail(1)).properties.selected, isTrue);
    expect(tester.widget<Semantics>(_thumbnail(0)).properties.selected, isFalse);
    await tester.tap(find.byIcon(CupertinoIcons.chevron_left));
    await _animate(tester);
    expect(find.text('a.png'), findsOneWidget);
    expect(_strip, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _animate(tester);
    expect(find.byType(LocalImageViewer), findsNothing);
  });

  testWidgets('桌面左上翻上一张、右下翻下一张，首尾不越界，Esc 一次返回', (tester) async {
    final files = _photos();
    await tester.pumpWidget(const CupertinoApp(home: SizedBox.shrink()));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push<void>(
      CupertinoPageRoute(builder: (_) => LocalImageViewer(files: files, initialIndex: 0, desktop: true)),
    );
    await _animate(tester);
    await _waitFor(tester, _mainImage);
    for (final (key, index) in [
      (LogicalKeyboardKey.arrowUp, 0),
      (LogicalKeyboardKey.arrowDown, 1),
      (LogicalKeyboardKey.arrowRight, 1),
      (LogicalKeyboardKey.arrowLeft, 0),
      (LogicalKeyboardKey.arrowLeft, 0),
      (LogicalKeyboardKey.arrowRight, 1),
      (LogicalKeyboardKey.arrowDown, 1),
      (LogicalKeyboardKey.arrowUp, 0),
    ]) {
      await tester.sendKeyEvent(key);
      await _animate(tester);
      expect(find.text(files[index].name), findsOneWidget, reason: key.keyLabel);
      expect(tester.widget<Semantics>(_thumbnail(index)).properties.selected, isTrue);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _animate(tester);
    expect(find.byType(LocalImageViewer), findsNothing);
  });

  testWidgets('滚轮达到八倍上限后可回到适配，隐藏控件时仍能切换图片', (tester) async {
    await tester.pumpWidget(CupertinoApp(home: LocalImageViewer(files: _photos(), initialIndex: 0, desktop: true)));
    await _waitFor(tester, _mainImage);
    final center = tester.getCenter(find.byType(PageView));
    for (var i = 0; i < 6; i++) {
      await tester.sendEventToBinding(PointerScrollEvent(position: center, scrollDelta: const Offset(0, -200)));
      await tester.pump();
    }
    expect(find.text('8×'), findsOneWidget);
    await tester.tap(find.text('8×'));
    await _animate(tester);
    expect(find.text('1×'), findsOneWidget);
    final before = _imageBounds(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(_rotationButton, findsNothing);
    expect(_strip, findsNothing);
    expect(_imageBounds(tester), before);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _animate(tester);
    await _waitFor(tester, _mainImage);
    final hidden = _imageBounds(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(_imageBounds(tester), hidden);
    expect(_strip, findsOneWidget);
    expect(find.text('b.png'), findsOneWidget);
  });

  testWidgets('手机整图适配时下滑可以返回文件页', (tester) async {
    final files = _photos();
    await tester.pumpWidget(const CupertinoApp(home: SizedBox.shrink()));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push<void>(
      CupertinoPageRoute(builder: (_) => LocalImageViewer(files: files, initialIndex: 0, desktop: false)),
    );
    await _animate(tester);
    await _waitFor(tester, _mainImage);
    await tester.drag(find.byType(PageView), const Offset(0, 220));
    await _animate(tester);
    expect(find.byType(LocalImageViewer), findsNothing);
  });

  testWidgets('本地文件恢复后可以重试，不残留失败页面', (tester) async {
    final dir = Directory.systemTemp.createTempSync('viewer-retry-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/missing.png');
    await tester.pumpWidget(
      CupertinoApp(home: LocalImageViewer(files: [_photo('missing.png', file)], initialIndex: 0)),
    );
    await _waitFor(tester, find.text('重试'));
    expect(_strip, findsNothing);
    expect(_close, findsOneWidget);
    _source.copySync(file.path);
    await tester.tap(find.text('重试'));
    await _waitFor(tester, _mainImage);
    expect(find.text('重试'), findsNothing);
    expect(find.byIcon(CupertinoIcons.chevron_left), findsNothing);
    expect(find.byIcon(CupertinoIcons.chevron_right), findsNothing);
    expect(find.byIcon(CupertinoIcons.fullscreen), findsNothing);
    expect(find.byIcon(CupertinoIcons.fullscreen_exit), findsNothing);
  });
}
