import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

// 64 逻辑像素的缩略图在 3 倍屏上也无需解码更大的帧。
const _thumbnailEdge = 192;

/// 预览策略。约束单帧的目标分辨率，原生解码器仍可能需要额外的临时内存。
enum ImagePreviewLimits {
  mobile(128, 100000000, 8000000, 4096),
  desktop(256, 200000000, 16000000, 8192);

  const ImagePreviewLimits(this.fileMiB, this.sourcePixels, this.previewPixels, this.longEdge);

  final int fileMiB;
  final int sourcePixels;
  final int previewPixels;
  final int longEdge;

  bool fits(int width, int height) => width <= longEdge && height <= longEdge && width * height <= previewPixels;

  /// 不放大小图。超长图即使降采样后短边不足一像素，也要保留一像素。
  Size target(int width, int height, {bool thumbnail = false}) {
    if (width <= 0 || height <= 0 || width * height > sourcePixels) {
      throw const _PreviewError('原图尺寸超出预览范围');
    }
    final edge = thumbnail ? _thumbnailEdge : longEdge;
    final scale = math.min(1.0, math.min(edge / math.max(width, height), math.sqrt(previewPixels / (width * height))));
    return Size(math.max(1, (width * scale).floor()).toDouble(), math.max(1, (height * scale).floor()).toDouble());
  }
}

/// 仅保留当前预览的帧，避免把逐张浏览过的大图放入全局 ImageCache。
class LocalImage extends StatefulWidget {
  const LocalImage({
    super.key,
    required this.path,
    required ValueChanged<Size> this.onDimensions,
    required ValueChanged<String> this.onError,
    this.onDecodedSize,
    this.desktop,
    this.animate = true,
  }) : isThumbnail = false;

  const LocalImage.thumbnail({super.key, required this.path, required bool this.desktop})
    : isThumbnail = true,
      animate = false,
      onDimensions = null,
      onDecodedSize = null,
      onError = null;

  final String path;
  final bool isThumbnail;
  final ValueChanged<Size>? onDimensions;
  final ValueChanged<Size>? onDecodedSize;
  final ValueChanged<String>? onError;
  final bool? desktop;
  final bool animate;

  @override
  State<LocalImage> createState() => _LocalImageState();
}

class _LocalImageState extends State<LocalImage> {
  static const _invalid = '图片已损坏或当前设备不支持此格式';
  static final _pending = <_LocalImageState>{};
  static int _running = 0;
  late final _listener = ImageStreamListener(_onFrame, onError: (_, _) => _fail(_invalid), reportErrors: false);
  int _request = 0;
  bool _failed = false;
  bool _tickerEnabled = true;
  late Size _original;
  ImageInfo? _frame;
  PictureInfo? _vector;
  ImageStreamCompleter? _stream;
  ImageStreamCompleterHandle? _paused;

  ImagePreviewLimits get _limits => (widget.desktop ?? (Platform.isWindows || Platform.isLinux || Platform.isMacOS))
      ? ImagePreviewLimits.desktop
      : ImagePreviewLimits.mobile;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(LocalImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.path != oldWidget.path ||
        widget.desktop != oldWidget.desktop ||
        widget.isThumbnail != oldWidget.isThumbnail) {
      _release();
      _failed = false;
      _schedule();
    } else if (widget.animate != oldWidget.animate) {
      _syncAnimation();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncAnimation();
  }

  void _schedule() {
    _request++;
    if (!widget.isThumbnail) {
      _pending.remove(this);
      unawaited(_load());
      return;
    }
    _pending.add(this);
    _drain();
  }

  // 只限制缩略图。每个名额涵盖文件读取直到首帧解码结束，主图不排队。
  static void _drain() {
    while (_running < 2 && _pending.isNotEmpty) {
      final next = _pending.first;
      _pending.remove(next);
      _running++;
      unawaited(
        next._load().whenComplete(() {
          _running--;
          _drain();
        }),
      );
    }
  }

  Future<void> _load() async {
    final request = _request;
    bool stale() => !mounted || _request != request;
    final file = File(widget.path);
    final vector = widget.path.toLowerCase().endsWith('.svg');
    final thumbnail = widget.isThumbnail;
    final limits = _limits;
    final maxMiB = vector ? _LocalSvgLoader.fileMiB : limits.fileMiB;
    try {
      final stat = await file.stat();
      if (stale()) return;
      if (stat.type != FileSystemEntityType.file) return _fail('图片已移除或无法读取');
      if (stat.size <= 0) return _fail('图片文件为空');
      if (stat.size > maxMiB * 1024 * 1024) return _fail('文件超过 $maxMiB MiB，无法预览');
      if (vector) {
        final loader = _LocalSvgLoader(file);
        final PictureInfo info;
        try {
          info = await vg.loadPicture(loader, null);
        } finally {
          svg.cache.evict(loader.cacheKey(null));
        }
        if (stale() || info.size.isEmpty || !info.size.isFinite) {
          info.picture.dispose();
          if (!stale()) _fail(_invalid);
          return;
        }
        if (thumbnail) {
          try {
            await _rasterize(request, info.size, (canvas) => canvas.drawPicture(info.picture));
          } finally {
            info.picture.dispose();
          }
          return;
        }
        setState(() => _vector = info);
        widget.onDimensions?.call(info.size);
        widget.onDecodedSize?.call(info.size);
        return;
      }

      // 使用原生文件缓冲区，避免在 Dart 堆中再拷贝一份完整文件。
      final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
      if (stale() || buffer.length > maxMiB * 1024 * 1024) {
        buffer.dispose();
        if (!stale()) _fail('文件超过 $maxMiB MiB，无法预览');
        return;
      }
      // 由引擎接管缓冲区与描述符。异步解码首帧时仍需要描述符持有的原图数据。
      late Size original;
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          original = Size(width.toDouble(), height.toDouble());
          final target = limits.target(width, height, thumbnail: thumbnail);
          return ui.TargetImageSize(width: target.width.toInt(), height: target.height.toInt());
        },
      );
      if (stale()) {
        codec.dispose();
        return;
      }
      // 部分平台的动图解码器忽略请求尺寸，必须在首帧解码前检查原始画布。
      if (codec.frameCount > 1 && !limits.fits(original.width.toInt(), original.height.toInt())) {
        codec.dispose();
        return _fail('动图尺寸过大，无法预览');
      }
      if (thumbnail) {
        final ui.Image image;
        try {
          image = (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
        if (stale()) {
          image.dispose();
          return;
        }
        if (image.width <= _thumbnailEdge && image.height <= _thumbnailEdge) {
          setState(() => _frame = ImageInfo(image: image));
        } else {
          // 某些动图解码器忽略请求尺寸。仅缩放首帧，及时释放原画布。
          try {
            if (!limits.fits(image.width, image.height)) return _fail(_invalid);
            await _rasterize(
              request,
              Size(image.width.toDouble(), image.height.toDouble()),
              (canvas) => canvas.drawImage(image, Offset.zero, Paint()..filterQuality = FilterQuality.low),
            );
          } finally {
            image.dispose();
          }
        }
        return;
      }
      _original = original;
      _stream = MultiFrameImageStreamCompleter(codec: Future.value(codec), scale: 1)..addListener(_listener);
    } on FileSystemException {
      if (!stale()) _fail('无法读取图片，请检查文件和访问权限');
    } catch (error) {
      if (!stale()) _fail(error is _PreviewError ? error.message : _invalid);
    }
  }

  Future<void> _rasterize(int request, Size size, void Function(Canvas) draw) async {
    final scale = _thumbnailEdge / size.longestSide;
    if (!scale.isFinite) throw const _PreviewError(_invalid);
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder)..scale(scale));
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(
        math.max(1, (size.width * scale).round()),
        math.max(1, (size.height * scale).round()),
      );
      if (!mounted || request != _request) {
        image.dispose();
        return;
      }
      setState(() => _frame = ImageInfo(image: image));
    } finally {
      picture.dispose();
    }
  }

  void _onFrame(ImageInfo info, bool synchronous) {
    final old = _frame;
    if (old != null && info.isCloneOf(old)) {
      info.dispose();
      return;
    }
    final image = info.image;
    if (!_limits.fits(image.width, image.height)) {
      info.dispose();
      return _fail('设备无法按预览尺寸解码此图片');
    }
    setState(() => _frame = info);
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    } else {
      _syncAnimation();
      widget.onDimensions?.call(_original);
      widget.onDecodedSize?.call(Size(image.width.toDouble(), image.height.toDouble()));
    }
  }

  // 允许相邻页显示首帧，只有当前可见页需要持续解码动图。
  void _syncAnimation() {
    final stream = _stream;
    if (stream == null || _frame == null) return;
    if (widget.animate && _tickerEnabled) {
      if (_paused == null) return;
      stream.addListener(_listener);
      _paused!.dispose();
      _paused = null;
    } else if (_paused == null) {
      _paused = stream.keepAlive();
      stream.removeListener(_listener);
    }
  }

  void _fail(String message) {
    _release();
    setState(() => _failed = true);
    widget.onError?.call(message);
  }

  void _release() {
    if (_paused == null) _stream?.removeListener(_listener);
    _paused?.dispose();
    _paused = null;
    _stream = null;
    _frame?.dispose();
    _frame = null;
    _vector?.picture.dispose();
    _vector = null;
  }

  @override
  void dispose() {
    _pending.remove(this);
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isThumbnail) {
      if (_frame case final frame?) return RawImage(image: frame.image, fit: BoxFit.cover);
      return ColoredBox(
        color: const Color(0xFF25262A),
        child: Center(
          child: Icon(
            _failed ? CupertinoIcons.exclamationmark_triangle : CupertinoIcons.photo,
            size: 17,
            color: _failed ? const Color(0xFFBABBC1) : const Color(0xFF777981),
          ),
        ),
      );
    }
    if (_failed) return const SizedBox.shrink();
    if (_vector case final info?) {
      return FittedBox(
        fit: BoxFit.contain,
        child: CustomPaint(size: info.size, painter: _SvgPainter(info.picture)),
      );
    }
    if (_frame case final frame?) {
      return RawImage(image: frame.image, fit: BoxFit.contain);
    }
    return const Center(child: CupertinoActivityIndicator(color: CupertinoColors.white));
  }
}

class _PreviewError implements Exception {
  const _PreviewError(this.message);
  final String message;
}

/// 与 SVG 编译一起在 flutter_svg 的工作 isolate 中校验，仅允许本地矢量内容。
class _LocalSvgLoader extends SvgFileLoader {
  const _LocalSvgLoader(super.file);
  static const fileMiB = 4;

  @override
  String provideSvg(void message) {
    // 文件可能在 stat 之后被写入或替换，实际读取也设置硬上限。
    final input = file.openSync();
    final String source;
    try {
      const maxBytes = fileMiB * 1024 * 1024;
      final length = input.lengthSync();
      if (length > maxBytes) throw const _PreviewError('SVG 文件超过 $fileMiB MiB，无法预览');
      source = utf8.decode(input.readSync(length));
    } finally {
      input.closeSync();
    }
    if (RegExp(r'<(?:[\w.-]+:)?image\b|<!ENTITY|<script\b|@import', caseSensitive: false).hasMatch(source)) {
      throw const _PreviewError('仅支持不含嵌入图片和脚本的 SVG');
    }
    final references = RegExp(r'''(?:\bhref\s*=\s*["']|url\(\s*["']?)([^"')]+)''', caseSensitive: false);
    if (references.allMatches(source).any((match) => !match[1]!.trimLeft().startsWith('#'))) {
      throw const _PreviewError('无法预览包含外部引用的 SVG');
    }
    return source;
  }
}

class _SvgPainter extends CustomPainter {
  const _SvgPainter(this.picture);
  final ui.Picture picture;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPicture(picture);

  @override
  bool shouldRepaint(_SvgPainter oldDelegate) => oldDelegate.picture != picture;
}
