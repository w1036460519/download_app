import 'package:cupertino_ui/cupertino_ui.dart';

/// 播放进度。拖动只预览时间，松手后才定位视频。
class PlayerSeekSlider extends StatefulWidget {
  const PlayerSeekSlider({
    super.key,
    required this.value,
    required this.buffered,
    required this.enabled,
    required this.accent,
    required this.time,
    required this.onStart,
    required this.onChanged,
    required this.onEnd,
  });

  final double value;
  final double buffered;
  final bool enabled;
  final Color accent;
  final String Function(double) time;
  final VoidCallback onStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<bool> onEnd;

  @override
  State<PlayerSeekSlider> createState() => _PlayerSeekSliderState();
}

class _PlayerSeekSliderState extends State<PlayerSeekSlider> {
  bool _dragging = false;

  void _start() {
    _dragging = true;
    widget.onStart();
  }

  void _finish(bool commit) {
    if (!_dragging) return;
    _dragging = false;
    widget.onEnd(commit);
  }

  void _commit(double fraction) {
    widget.onStart();
    widget.onChanged(fraction);
    widget.onEnd(true);
  }

  @override
  Widget build(BuildContext context) {
    final PlayerSeekSlider(:value, :buffered, :enabled, :accent, :time, :onChanged) = widget;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(
      builder: (context, box) {
        // CupertinoSlider 的轨道两端各留 8 点，滑块中心还需留出半径。
        const inset = 8.0 + CupertinoThumbPainter.radius;
        final travel = box.maxWidth - 2 * inset;
        if (travel <= 0) return const SizedBox(height: 44);
        double fraction(double x) {
          final v = ((x - inset) / travel).clamp(0.0, 1.0);
          return rtl ? 1 - v : v;
        }

        final next = (value + .05).clamp(0.0, 1.0);
        final previous = (value - .05).clamp(0.0, 1.0);
        return Semantics(
          slider: true,
          enabled: enabled,
          label: '播放进度',
          value: time(value),
          increasedValue: time(next),
          decreasedValue: time(previous),
          onIncrease: enabled ? () => _commit(next) : null,
          onDecrease: enabled ? () => _commit(previous) : null,
          excludeSemantics: true,
          // 滑块自身处理拖动，外层只补足轨道点击和从空白处开始的拖动。
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: enabled ? (d) => _commit(fraction(d.localPosition.dx)) : null,
            onHorizontalDragStart: enabled
                ? (d) {
                    _start();
                    onChanged(fraction(d.localPosition.dx));
                  }
                : null,
            onHorizontalDragUpdate: enabled ? (d) => onChanged(fraction(d.localPosition.dx)) : null,
            onHorizontalDragEnd: enabled ? (_) => _finish(true) : null,

            child: SizedBox(
              height: 44,
              child: Stack(
                alignment: Alignment.center,
                fit: StackFit.expand,
                children: [
                  // 缓存色衬在半透明轨道下，已播放部分由 CupertinoSlider 绘制。
                  if (buffered > value)
                    PositionedDirectional(
                      start: inset + travel * value,
                      width: travel * (buffered - value),
                      top: 21,
                      height: 2,
                      child: const ColoredBox(color: Color(0xFF858585)),
                    ),
                  Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerCancel: (_) => _finish(false),
                    child: CupertinoSlider(
                      value: value,
                      activeColor: accent,
                      onChangeStart: enabled ? (_) => _start() : null,
                      onChanged: enabled ? onChanged : null,
                      onChangeEnd: enabled
                          ? (v) {
                              if (!_dragging) return;
                              onChanged(v);
                              _finish(true);
                            }
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
