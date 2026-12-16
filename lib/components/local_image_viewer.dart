import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../engine/models/task_file.dart';
import '../utils/file_icon.dart';
import '../utils/format_util.dart';
import 'middle_ellipsis_text.dart';
import 'viewer/image_viewport.dart';
import 'viewer/local_image.dart';
import 'viewer/thumbnail_strip.dart';
import 'viewer/viewer_system_bars.dart';

part 'viewer/mobile/mobile_image_viewer.dart';
part 'viewer/viewer_controls.dart';

/// 移动端全屏查看本地图片，列表顺序由来源页面决定。
class LocalImageViewer extends StatefulWidget {
  const LocalImageViewer({super.key, required this.files, required this.initialIndex})
    : assert(initialIndex >= 0 && initialIndex < files.length);

  final List<TaskFile> files;
  final int initialIndex;

  static bool supportsFile(TaskFile file) => !file.isDirectory && FileIcon.kindOf(file.name) == 'image';

  static String? _unavailable(TaskFile file) {
    if (file.totalDone case final int done when done >= 0 && done < file.totalSize) {
      return '图片尚未下载完成，请稍后再试。';
    }
    if (file.fullPath.isEmpty) return '没有找到图片的本地路径。';
    return null;
  }

  static Future<void> open(BuildContext context, TaskFile file, {required List<TaskFile> gallery}) async {
    if (!supportsFile(file)) return;
    if (_unavailable(file) case final String message) {
      await showCupertinoDialog<void>(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: const Text('暂时无法预览'),
          content: Text(message),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('好'))],
        ),
      );
      return;
    }
    // 同一路径只出现一次。过滤掉目录、非图片以及尚未完成的下载。
    final images = <String, TaskFile>{
      for (final item in gallery)
        if (supportsFile(item) && _unavailable(item) == null) item.fullPath: item,
      file.fullPath: file,
    };
    final files = images.values.toList(growable: false);
    final index = files.indexOf(file);
    final viewer = LocalImageViewer(files: files, initialIndex: index);
    await Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: 'image-viewer'),
        transitionDuration: const Duration(milliseconds: 190),
        reverseTransitionDuration: const Duration(milliseconds: 160),
        pageBuilder: (_, _, _) => viewer,
        transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  State<LocalImageViewer> createState() => _LocalImageViewerState();
}

class _LocalImageViewerState extends State<LocalImageViewer> with SingleTickerProviderStateMixin {
  late int _index = widget.initialIndex;
  late final _pages = PageController(initialPage: _index);
  final _dimensions = <int, Size>{};
  final _reduced = <int>{};
  final _errors = <int, String>{};
  final _retries = <int, int>{};
  bool _visible = true;
  int _turns = 0;

  final _pose = ValueNotifier<ImagePose>(ImageViewport.fit);
  // 平移时只通知画布，不重建工具栏。
  final _toolbarZoom = ValueNotifier(1.0);
  final _panEnabled = ValueNotifier(false);
  late final _animation = AnimationController(vsync: this, duration: const Duration(milliseconds: 190))
    ..addListener(_animate);
  ImagePose _start = ImageViewport.fit;
  ImagePose _end = ImageViewport.fit;
  Offset _focal = Offset.zero;
  Offset _doubleTap = Offset.zero;
  Size _area = Size.zero;

  int get _count => widget.files.length;
  bool get _ready => _dimensions.containsKey(_index) && !_errors.containsKey(_index);
  bool get _zoomed => _pose.value.zoom > 1;
  ImageViewport get _viewport {
    final image = _dimensions[_index] ?? Size.zero;
    return ImageViewport(_area, _turns.isOdd ? image.flipped : image);
  }

  @override
  void dispose() {
    _animation.dispose();
    _pages.dispose();
    _pose.dispose();
    _toolbarZoom.dispose();
    _panEnabled.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).maybePop();
  void _toggleControls() => setState(() => _visible = !_visible);

  void _setPose(ImagePose pose) {
    _pose.value = pose;
    _toolbarZoom.value = pose.zoom;
    // 只在适配与放大之间切换时变更翻页手势，连续缩放只更新图片与倍率。
    _panEnabled.value = _zoomed;
  }

  void _animate() {
    final t = Curves.easeOutCubic.transform(_animation.value);
    _setPose(
      _viewport.constrain(_start.zoom + (_end.zoom - _start.zoom) * t, Offset.lerp(_start.offset, _end.offset, t)!),
    );
  }

  void _stepZoom(int direction) {
    // 连续点击时按上一次的目标倍率累加，避免取到动画中间值。
    final zoom = _animation.isAnimating ? _end.zoom : _pose.value.zoom;
    _zoomTo(zoom + direction * 0.5);
  }

  void _zoomTo(double zoom, [Offset? point]) {
    if (!_ready) return;
    _animation.stop();
    final focus = point ?? _area.center(Offset.zero);
    _start = _pose.value;
    _end = _viewport.transform(_start, zoom, focus, focus);
    if (MediaQuery.disableAnimationsOf(context)) {
      _setPose(_end);
    } else {
      _animation.forward(from: 0);
    }
  }

  void _retry(int i) {
    setState(() {
      _errors.remove(i);
      _dimensions.remove(i);
      _reduced.remove(i);
      _retries[i] = (_retries[i] ?? 0) + 1;
    });
  }

  void _resetPose() {
    _animation.stop();
    _setPose(ImageViewport.fit);
  }

  void _rotate() {
    if (!_ready) return;
    _resetPose();
    setState(() => _turns = (_turns - 1) % 4);
  }

  void _go(int delta) => _selectPage(_index + delta);

  void _selectPage(int page) {
    if (page < 0 || page >= _count || !_pages.hasClients) return;
    // 远距离选图直接定位，避免沿途解码无关的大图。
    if ((page - _index).abs() > 1 || MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(page);
    } else {
      unawaited(_pages.animateToPage(page, duration: const Duration(milliseconds: 215), curve: Curves.easeOutCubic));
    }
  }

  void _pageChanged(int page) {
    _resetPose();
    setState(() {
      _index = page;
      _turns = 0;
      _visible = _visible || _errors.containsKey(page);
    });
  }

  void _scaleStart(ScaleStartDetails details) {
    _animation.stop();
    _start = _viewport.constrain(_pose.value.zoom, _pose.value.offset);
    _focal = details.localFocalPoint;
  }

  void _scaleUpdate(ScaleUpdateDetails details) {
    _setPose(_viewport.transform(_start, _start.zoom * details.scale, _focal, details.localFocalPoint));
  }

  Widget _page(BuildContext context, int i) {
    final file = widget.files[i];
    final active = i == _index;
    if (_errors[i] case final String error) return _failure(i, error);
    final image = Semantics(
      image: true,
      label: file.name,
      child: RepaintBoundary(
        child: RotatedBox(
          quarterTurns: active ? _turns : 0,
          child: LocalImage(
            key: ValueKey((file.fullPath, _retries[i])),
            path: file.fullPath,
            animate: active && !MediaQuery.disableAnimationsOf(context),
            onDimensions: (size) {
              if (!mounted || _dimensions[i] == size) return;
              setState(() => _dimensions[i] = size);
            },
            onDecodedSize: (size) {
              if (!mounted || _dimensions[i] == size || _reduced.contains(i)) return;
              setState(() => _reduced.add(i));
            },
            onError: (message) {
              if (!mounted) return;
              setState(() {
                _errors[i] = message;
                if (i == _index) _visible = true;
              });
            },
          ),
        ),
      ),
    );
    return ClipRect(
      child: ValueListenableBuilder<ImagePose>(
        valueListenable: _pose,
        child: image,
        builder: (_, value, child) {
          final pose = active ? _viewport.constrain(value.zoom, value.offset) : ImageViewport.fit;
          return Transform.translate(
            offset: pose.offset,
            child: Transform.scale(scale: pose.zoom, child: child),
          );
        },
      ),
    );
  }

  Widget _canvas() => LayoutBuilder(
    builder: (context, constraints) {
      _area = constraints.biggest;
      return ValueListenableBuilder<bool>(
        valueListenable: _panEnabled,
        builder: (_, panEnabled, _) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTapDown: (d) => _doubleTap = d.localPosition,
          onDoubleTap: () => _zoomTo(_zoomed ? 1 : 2.5, _doubleTap),
          onScaleStart: _scaleStart,
          onScaleUpdate: _scaleUpdate,
          child: PageView.builder(
            controller: _pages,
            physics: panEnabled ? const NeverScrollableScrollPhysics() : const ClampingScrollPhysics(),
            onPageChanged: _pageChanged,
            itemCount: _count,
            itemBuilder: _page,
          ),
        ),
      );
    },
  );

  Widget _imageCanvas() => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: _toggleControls,
    child: RepaintBoundary(child: _canvas()),
  );

  @override
  Widget build(BuildContext context) => _mobileViewer();
}
