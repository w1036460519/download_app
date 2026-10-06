import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../common/control_size.dart';
import '../common/sizes.dart';

/// 桌面端开关 — 纯 Flutter 自绘仿 macOS NSSwitch
///
/// API 参数对齐 macos_ui 2.2.2 [MacosSwitch]，颜色使用 Material [ColorScheme]
/// 自动适配亮暗主题，尺寸使用 [AppleSizes] + [ControlSizeMetrics]。
///
/// 尺寸令牌映射（来源：macos_ui 源码 + Apple HIG）：
/// - 轨道/滑块尺寸按 [ControlSize] 令牌映射（见 [ControlSizeMetrics]）
/// - 边框厚度 [AppleSizes.dividerThickness]（0.5pt）
class DesktopSwitch extends StatefulWidget {
  /// 当前开关状态
  final bool value;

  /// 控件尺寸（默认 [ControlSize.regular]）
  final ControlSize size;

  /// 状态变更回调（为 null 时显示为禁用态）
  final ValueChanged<bool>? onChanged;

  /// 拖拽起始行为
  final DragStartBehavior dragStartBehavior;

  /// 开启态轨道颜色（默认 [ColorScheme.primary]）
  final Color? activeColor;

  /// 关闭态轨道颜色（默认自动取灰色系）
  final Color? trackColor;

  /// 滑块颜色（默认白色 / 深色模式浅灰）
  final Color? knobColor;

  /// 语义标签（无障碍）
  final String? semanticLabel;

  const DesktopSwitch({
    super.key,
    required this.value,
    this.size = ControlSize.regular,
    this.onChanged,
    this.dragStartBehavior = DragStartBehavior.start,
    this.activeColor,
    this.trackColor,
    this.knobColor,
    this.semanticLabel,
  });

  @override
  State<DesktopSwitch> createState() => _DesktopSwitchState();
}

class _DesktopSwitchState extends State<DesktopSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _positionController;
  late final CurvedAnimation _position;

  bool get _isInteractive => widget.onChanged != null;

  @override
  void initState() {
    super.initState();
    _positionController = AnimationController(
      duration: const Duration(milliseconds: 300),
      value: widget.value ? 1.0 : 0.0,
      vsync: this,
    );
    _position = CurvedAnimation(
      parent: _positionController,
      curve: Curves.ease,
    );
  }

  @override
  void didUpdateWidget(DesktopSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) {
      _resumeAnimation(isLinear: false);
    }
  }

  void _resumeAnimation({required bool isLinear}) {
    _position
      ..curve = isLinear ? Curves.linear : Curves.ease
      ..reverseCurve = isLinear ? Curves.linear : Curves.ease.flipped;
    if (widget.value) {
      _positionController.forward();
    } else {
      _positionController.reverse();
    }
  }

  void _handleTap() {
    if (_isInteractive) widget.onChanged!(!widget.value);
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!_isInteractive) return;
    final (trackW, _) = widget.size.switchTrackSize;
    final knobSize = widget.size.switchKnobSize;
    final innerLength = trackW - knobSize;
    _position
      ..curve = Curves.linear
      ..reverseCurve = Curves.linear;
    final delta = details.primaryDelta! / innerLength;
    switch (Directionality.of(context)) {
      case TextDirection.rtl:
        _positionController.value -= delta;
      case TextDirection.ltr:
        _positionController.value += delta;
    }
  }

  void _handleDragEnd(_) {
    if (_positionController.value >= 0.5 != widget.value) {
      widget.onChanged!(!widget.value);
    }
    _resumeAnimation(isLinear: true);
  }

  @override
  void dispose() {
    _positionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (trackW, trackH) = widget.size.switchTrackSize;
    final knobSize = widget.size.switchKnobSize;
    final knobRadius = knobSize / 2;

    // 主题感知默认颜色
    final activeColor = widget.activeColor ?? scheme.primary;
    final trackColor =
        widget.trackColor ??
        (scheme.brightness == Brightness.dark
            ? const Color(0xFF424242)
            : const Color(0xFFE4E2E4));
    final knobColor =
        widget.knobColor ??
        (scheme.brightness == Brightness.dark
            ? const Color(0xFFCFCFCF)
            : Colors.white);
    final borderColor = scheme.brightness == Brightness.dark
        ? const Color(0xFF656565)
        : const Color(0xFFD7D7D7);

    final opacity = _isInteractive ? 1.0 : 0.4;

    return Semantics(
      label: widget.semanticLabel,
      checked: widget.value,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _isInteractive ? _handleTap : null,
        onHorizontalDragUpdate: _isInteractive ? _handleDragUpdate : null,
        onHorizontalDragEnd: _isInteractive ? _handleDragEnd : null,
        dragStartBehavior: widget.dragStartBehavior,
        child: Opacity(
          opacity: opacity,
          child: AnimatedBuilder(
            animation: _position,
            builder: (context, _) {
              final t = _position.value;
              final trackPaint = Color.lerp(trackColor, activeColor, t)!;
              final resolvedBorder = t > 0.5
                  ? Color.lerp(borderColor, activeColor, 0.6)!
                  : borderColor;
              final knobCenter = knobRadius + t * (trackW - knobSize);

              return SizedBox(
                width: trackW,
                height: trackH,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(trackH / 2),
                  child: Stack(
                    children: [
                      // 轨道
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(trackH / 2),
                          color: trackPaint,
                          border: Border.all(
                            color: resolvedBorder,
                            width: AppleSizes.dividerThickness,
                          ),
                        ),
                      ),
                      // 滑块
                      Positioned(
                        left: knobCenter - knobRadius,
                        top: (trackH - knobSize) / 2,
                        child: Container(
                          width: knobSize,
                          height: knobSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: knobColor,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.15),
                                blurRadius: 2,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
