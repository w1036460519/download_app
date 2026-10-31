import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

class CupertinoCircularProgress extends StatelessWidget {
  /// Cupertino 风格圆形进度指示器。
  ///
  /// 支持自定义进度、圆环尺寸、颜色、端点样式及中心图标。
  /// 颜色支持 Cupertino 动态颜色，可适配浅色和深色模式。
  const CupertinoCircularProgress({
    super.key,

    /// 当前进度，取值范围为 0.0 ~ 1.0。
    ///
    /// 例如：0.65 表示完成 65%。
    required this.value,

    /// 圆环整体尺寸，单位为逻辑像素（pt）。
    ///
    /// 宽度和高度相同，默认值为 64。
    this.size = 64,

    /// 圆环线条的粗细，单位为逻辑像素（pt）。
    ///
    /// 默认值为 4。
    this.strokeWidth = 4,

    /// 已完成进度的颜色。
    ///
    /// 默认使用当前 CupertinoTheme 的主色，
    /// 支持 CupertinoDynamicColor。
    this.progressColor,

    /// 未完成进度轨道的颜色。
    ///
    /// 默认使用 CupertinoColors.systemFill，
    /// 会根据系统外观自动适配颜色。
    this.trackColor = CupertinoColors.systemFill,

    /// 圆弧端点的样式。
    ///
    /// StrokeCap.round：圆头。
    /// StrokeCap.butt：平头。
    /// StrokeCap.square：方头。
    ///
    /// 默认使用圆头。
    this.strokeCap = StrokeCap.round,

    /// 圆环中心显示的图标。
    ///
    /// 设置后显示图标，不设置则只显示圆环。
    this.icon,

    /// 中心图标的尺寸，单位为逻辑像素（pt）。
    ///
    /// 默认值为 22。
    this.iconSize = 22,

    /// 中心图标的颜色。
    ///
    /// 默认使用 CupertinoColors.secondaryLabel，
    /// 支持 CupertinoDynamicColor。
    this.iconColor,

    /// 进度圆弧的起始角度，单位为弧度。
    ///
    /// 默认值为 -π / 2，即从圆环顶部（12 点钟方向）开始。
    /// 正值表示顺时针旋转，负值表示逆时针方向。
    this.startAngle = -math.pi / 2,
  });

  /// 当前进度，范围为 0.0 ~ 1.0。
  final double value;

  /// 圆环整体尺寸，宽度和高度相同。
  final double size;

  /// 圆环线条粗细。
  final double strokeWidth;

  /// 已完成进度的颜色。
  final Color? progressColor;

  /// 未完成进度轨道的颜色。
  final Color trackColor;

  /// 圆弧端点样式。
  final StrokeCap strokeCap;

  /// 圆环中心的可选图标。
  final IconData? icon;

  /// 中心图标尺寸。
  final double iconSize;

  /// 中心图标颜色。
  final Color? iconColor;

  /// 进度圆弧起始角度，单位为弧度。
  final double startAngle;

  @override
  Widget build(BuildContext context) {
    final theme = CupertinoTheme.of(context);

    final resolvedProgressColor = CupertinoDynamicColor.resolve(progressColor ?? theme.primaryColor, context);

    final resolvedTrackColor = CupertinoDynamicColor.resolve(trackColor, context);

    final resolvedIconColor = CupertinoDynamicColor.resolve(iconColor ?? CupertinoColors.secondaryLabel, context);

    final progress = value.isNaN ? 0.0 : value.clamp(0.0, 1.0).toDouble();

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _CupertinoCircularProgressPainter(
              value: progress,
              strokeWidth: strokeWidth,
              progressColor: resolvedProgressColor,
              trackColor: resolvedTrackColor,
              strokeCap: strokeCap,
              startAngle: startAngle,
            ),
          ),
          if (icon != null) Icon(icon, size: iconSize, color: resolvedIconColor),
        ],
      ),
    );
  }
}

class _CupertinoCircularProgressPainter extends CustomPainter {
  const _CupertinoCircularProgressPainter({
    required this.value,
    required this.strokeWidth,
    required this.progressColor,
    required this.trackColor,
    required this.strokeCap,
    required this.startAngle,
  });

  final double value;
  final double strokeWidth;
  final Color progressColor;
  final Color trackColor;
  final StrokeCap strokeCap;
  final double startAngle;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    final radius = math.min(size.width, size.height) / 2 - strokeWidth / 2;

    if (radius <= 0) return;

    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..isAntiAlias = true;

    final progressPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = strokeCap
      ..isAntiAlias = true;

    // 完整背景圆环。
    canvas.drawCircle(center, radius, trackPaint);

    if (value <= 0) return;

    if (value >= 1) {
      canvas.drawCircle(center, radius, progressPaint);
      return;
    }

    // 已完成进度。
    canvas.drawArc(rect, startAngle, math.pi * 2 * value, false, progressPaint);
  }

  @override
  bool shouldRepaint(covariant _CupertinoCircularProgressPainter oldDelegate) {
    return oldDelegate.value != value ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.progressColor != progressColor ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.strokeCap != strokeCap ||
        oldDelegate.startAngle != startAngle;
  }
}
