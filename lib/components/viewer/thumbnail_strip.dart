import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../engine/models/task_file.dart';
import 'local_image.dart';

/// 缩略图独立于主图手势区域。浏览列表不会切图，点击后才切换主图。
class ThumbnailStrip extends StatefulWidget {
  const ThumbnailStrip({
    super.key,
    required this.files,
    required this.selected,
    required this.width,
    required this.onSelected,
    required this.retries,
  });

  final List<TaskFile> files;
  final int selected;
  final double width;
  final ValueChanged<int> onSelected;
  final Map<int, int> retries;

  static const height = 52.0;
  static const itemWidth = height + 2;

  @override
  State<ThumbnailStrip> createState() => _ThumbnailStripState();
}

class _ThumbnailStripState extends State<ThumbnailStrip> {
  late final _scroll = ScrollController(initialScrollOffset: _target, keepScrollOffset: false);

  double get _target {
    final stride = ThumbnailStrip.itemWidth;
    final end = math.max(0.0, stride * widget.files.length - widget.width);
    return ((widget.selected + .5) * stride - widget.width / 2).clamp(0.0, end);
  }

  @override
  void didUpdateWidget(ThumbnailStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final resized = oldWidget.width != widget.width;
    if (!resized && oldWidget.selected == widget.selected) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final distance = (_scroll.offset - _target).abs();
      if (distance < .5) return;
      if (resized || distance > widget.width || MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(_target);
      } else {
        unawaited(_scroll.animateTo(_target, duration: const Duration(milliseconds: 180), curve: Curves.easeOutCubic));
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.width,
      height: ThumbnailStrip.height,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          controller: _scroll,
          padding: EdgeInsets.zero,
          itemCount: widget.files.length,
          itemExtent: ThumbnailStrip.itemWidth,
          scrollCacheExtent: ScrollCacheExtent.pixels(ThumbnailStrip.itemWidth),
          itemBuilder: _thumbnail,
        ),
      ),
    );
  }

  Widget _thumbnail(BuildContext context, int index) {
    final selected = widget.selected == index;
    final file = widget.files[index];
    return Semantics(
      key: ValueKey('viewer-thumbnail-$index'),
      selected: selected,
      label: '第 ${index + 1} 张，${file.name}',
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: () => widget.onSelected(index),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(
            border: Border.all(color: selected ? const Color(0xFF75BDFF) : CupertinoColors.transparent, width: 2),
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.all(2),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(color: selected ? CupertinoColors.transparent : const Color(0x33000000)),
              child: SizedBox.expand(
                child: LocalImage.thumbnail(key: ValueKey((file.fullPath, widget.retries[index])), path: file.fullPath),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
