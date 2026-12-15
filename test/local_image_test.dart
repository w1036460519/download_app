import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/viewer/local_image.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('手机和桌面的预览同时限制单帧像素和长边，不放大小图', () {
    const mobile = ImagePreviewLimits.mobile;
    const desktop = ImagePreviewLimits.desktop;
    expect(mobile.target(64, 40), const Size(64, 40));
    expect(mobile.target(10000, 1), const Size(4096, 1));
    expect(desktop.target(10, 10000), const Size(8, 8192));
    expect(mobile.target(4000, 2000), const Size(4000, 2000));
    expect(desktop.target(8000, 8000), const Size(4000, 4000));
    for (final limits in ImagePreviewLimits.values) {
      final target = limits.target(12000, 8000);
      expect(target.width * target.height, lessThanOrEqualTo(limits.previewPixels));
      expect(target.aspectRatio, closeTo(1.5, .001));
      expect(() => limits.target(0, 1), throwsException);
      expect(() => limits.target(20000, 20000), throwsException);
    }
    expect(() => mobile.target(10001, 10000), throwsException);
    expect(desktop.target(10001, 10000).isEmpty, isFalse);
  });

  testWidgets('缩略图最多同时读取两项，移除排队的项不会阻塞主图', (tester) async {
    final pending = Completer<FileStat>();
    final calls = <String>[];
    final missing = FileStat.statSync('thumbnail-test-missing.png');
    await IOOverrides.runZoned(
      () async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Stack(
              children: [
                for (var i = 0; i < 5; i++) LocalImage.thumbnail(path: 'thumb-$i.png', desktop: false),
                LocalImage(path: 'main.png', onDimensions: (_) {}, onError: (_) {}),
              ],
            ),
          ),
        );
        expect(calls, ['thumb-0.png', 'thumb-1.png', 'main.png']);
        await tester.pumpWidget(const SizedBox.shrink());
        pending.complete(missing);
        await tester.pump();
        expect(calls, hasLength(3));
      },
      stat: (path) {
        calls.add(path);
        return pending.future;
      },
    );
  });

  testWidgets('缩略图按小尺寸裁切显示，矢量图转小图，损坏和丢失使用静态占位', (tester) async {
    final dir = Directory.systemTemp.createTempSync('thumbnail-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final svg = File('${dir.path}/sample.svg')
      ..writeAsStringSync(
        '<svg xmlns="http://www.w3.org/2000/svg" width="2000" height="1000">'
        '<rect width="2000" height="1000" fill="#2672C8"/></svg>',
      );
    final bad = File('${dir.path}/bad.png')..writeAsStringSync('broken');
    final paths = [File('assets/qingqu_app_icon.png').absolute.path, svg.path, bad.path, '${dir.path}/missing.jpg'];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            for (final path in paths)
              SizedBox.square(dimension: 60, child: LocalImage.thumbnail(path: path, desktop: true)),
          ],
        ),
      ),
    );
    expect(find.byType(CupertinoActivityIndicator), findsNothing);
    await _waitFor(
      tester,
      () =>
          find.byType(RawImage).evaluate().length == 2 &&
          find.byIcon(CupertinoIcons.exclamationmark_triangle).evaluate().length == 2,
    );
    final images = tester.widgetList<RawImage>(find.byType(RawImage)).toList();
    expect(images.every((image) => image.fit == BoxFit.cover), isTrue);
    expect(images.map((image) => image.image!.width), [192, 192]);
    expect(images.map((image) => image.image!.height), [192, 96]);
  });

  testWidgets('本地图片在原生解码时缩小，回调保留原图尺寸，切图后释放旧帧', (tester) async {
    final dir = Directory.systemTemp.createTempSync('download-preview-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final png = File('${dir.path}/wide.png');
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xFF2672C8), BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(8192, 8);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      png.writeAsBytesSync(data!.buffer.asUint8List());
      image.dispose();
      picture.dispose();
    });

    final sizes = <Size>[];
    final previews = <Size>[];
    final errors = <String>[];
    Widget preview(String path, {bool animate = true}) => LocalImage(
      path: path,
      desktop: false,
      animate: animate,
      onDimensions: sizes.add,
      onDecodedSize: previews.add,
      onError: errors.add,
    );
    await tester.pumpWidget(preview(png.path, animate: false));
    await _waitFor(tester, () => sizes.isNotEmpty || errors.isNotEmpty);
    expect(errors, isEmpty);
    expect(sizes.single, const Size(8192, 8));
    expect(previews.single, const Size(4096, 4));
    expect(find.byType(RawImage), findsOneWidget);
    await tester.pumpWidget(preview(png.path));
    expect(sizes, hasLength(1));

    await tester.pumpWidget(preview('${dir.path}/missing.jpg'));
    await _waitFor(tester, () => errors.isNotEmpty);
    expect(find.byType(RawImage), findsNothing);
    expect(errors.single, contains('无法读取'));
    final damaged = File('${dir.path}/damaged.png')..writeAsStringSync('invalid');
    await tester.pumpWidget(preview(damaged.path));
    await _waitFor(tester, () => errors.length == 2);
    expect(errors.last, contains('损坏'));
  });

  testWidgets('完整解码大于单个数据块的真实 PNG，异步加载首帧前不释放文件缓冲区', (tester) async {
    final sizes = <Size>[];
    final errors = <String>[];
    await tester.pumpWidget(
      LocalImage(path: File('assets/qingqu_app_icon.png').absolute.path, onDimensions: sizes.add, onError: errors.add),
    );
    await _waitFor(tester, () => sizes.isNotEmpty || errors.isNotEmpty);
    expect(errors, isEmpty);
    final image = tester.widget<RawImage>(find.byType(RawImage)).image!;
    expect(sizes.single, Size(image.width.toDouble(), image.height.toDouble()));
  });

  testWidgets('动图相邻页停在首帧，进入后才播放，拒绝超出预览边界的动画画布', (tester) async {
    final dir = Directory.systemTemp.createTempSync('gif-preview-');
    addTearDown(() => dir.deleteSync(recursive: true));
    // 1 × 1 的红绿双色 GIF，每帧 100 ms。
    final gif = base64Decode(
      'R0lGODlhAQABAIAAAP8AAAD/ACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAAAQABAAACAkQBACH5BAAKAAAALAAAAAABAAEAAAICTAEAOw==',
    );
    final file = File('${dir.path}/animated.gif')..writeAsBytesSync(gif);
    final sizes = <Size>[];
    final errors = <String>[];
    Widget preview(File file, {required bool active}) =>
        LocalImage(path: file.path, desktop: false, animate: active, onDimensions: sizes.add, onError: errors.add);
    ui.Image frame() => tester.widget<RawImage>(find.byType(RawImage)).image!;
    await tester.pumpWidget(preview(file, active: false));
    await _waitFor(tester, () => sizes.isNotEmpty || errors.isNotEmpty);
    expect(errors, isEmpty);
    final first = frame();
    await tester.pump(const Duration(milliseconds: 300));
    expect(frame(), same(first));
    await tester.pumpWidget(preview(file, active: true));
    await _waitFor(tester, () => frame() != first);
    expect(sizes.single, const Size(1, 1));
    gif[7] = 32; // 8193 × 1
    final large = File('${dir.path}/oversized.gif')..writeAsBytesSync(gif);
    await tester.pumpWidget(preview(large, active: true));
    await _waitFor(tester, () => errors.isNotEmpty);
    expect(errors.single, contains('动图尺寸过大'));

    Widget thumbnail(File source) => Directionality(
      textDirection: TextDirection.ltr,
      child: LocalImage.thumbnail(path: source.path, desktop: false),
    );
    await tester.pumpWidget(thumbnail(file));
    await _waitFor(tester, () => find.byType(RawImage).evaluate().isNotEmpty);
    final still = frame();
    await tester.pump(const Duration(milliseconds: 300));
    expect(frame(), same(still));
    await tester.pumpWidget(thumbnail(large));
    await _waitFor(tester, () => find.byIcon(CupertinoIcons.exclamationmark_triangle).evaluate().isNotEmpty);
    expect(find.byType(RawImage), findsNothing);
  });

  testWidgets('本地矢量图保留画布尺寸，拒绝外链和嵌入位图', (tester) async {
    final dir = Directory.systemTemp.createTempSync('svg-preview-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final sizes = <Size>[];
    final errors = <String>[];
    Future<void> show(String name, String contents) async {
      final file = File('${dir.path}/$name.svg')
        ..writeAsStringSync('<svg xmlns="http://www.w3.org/2000/svg" width="120" height="45">$contents</svg>');
      final count = sizes.length + errors.length;
      await tester.pumpWidget(LocalImage(path: file.path, onDimensions: sizes.add, onError: errors.add));
      await _waitFor(tester, () => sizes.length + errors.length > count);
    }

    await show('vector', '<rect width="120" height="45" fill="#3478ff"/>');
    expect(errors, isEmpty);
    expect(sizes.single, const Size(120, 45));
    await show('link', '<use href="https://example.invalid/img.svg#icon"/>');
    expect(errors.single, contains('外部引用'));
    await show('bitmap', '<image href="data:image/png;base64,AA=="/>');
    expect(errors.last, contains('嵌入图片'));
  });
}

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  // 原生解码与文件 IO 使用真实时钟，逐帧泵送直至异步回调交付结果。
  for (var i = 0; i < 200 && !ready(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(ready(), isTrue);
  await tester.pump();
}
