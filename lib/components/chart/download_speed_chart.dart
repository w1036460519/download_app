import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

/// 等间隔采样的下载速率图。数据单位为字节/秒，由调用方负责采样。
/// 负数和非有限值表示未知，会断开曲线；组件不持有任务或定时器。
class DownloadSpeedChart extends StatelessWidget {
  const DownloadSpeedChart({
    super.key,
    required this.samples,
    this.height = 120,
    this.color,
    this.capacity = 60,
    this.uploadSamples = const [],
    this.uploadColor,
  });

  final List<double> samples;
  final List<double> uploadSamples;
  final Color? uploadColor;
  final double height;
  final Color? color;
  final int capacity;

  @override
  Widget build(BuildContext context) {
    final limit = math.max(2, capacity);
    final values = List<double>.unmodifiable(samples.skip(math.max(0, samples.length - limit)));
    final tint = CupertinoDynamicColor.resolve(color ?? CupertinoTheme.of(context).primaryColor, context);
    final uploads = List<double>.unmodifiable(uploadSamples.skip(math.max(0, uploadSamples.length - limit)));
    final green = CupertinoDynamicColor.resolve(uploadColor ?? CupertinoColors.systemGreen, context);
    final peak = [...values, ...uploads].where((v) => v.isFinite && v >= 0).fold<double>(1, math.max) * 1.15;
    final available = [...values, ...uploads].any((v) => v.isFinite && v >= 0);
    return Semantics(
      label: available ? '传输速率趋势，最近 ${values.length} 个采样点' : '传输速率趋势，暂无数据',
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: available
            ? CustomPaint(
                painter: _SpeedPainter(values, limit, tint, peak, true),
                foregroundPainter: _SpeedPainter(uploads, limit, green, peak, false),
              )
            : Center(
                child: Text(
                  '暂无速率数据',
                  style: TextStyle(fontSize: 13, color: CupertinoColors.secondaryLabel.resolveFrom(context)),
                ),
              ),
      ),
    );
  }
}

class _SpeedPainter extends CustomPainter {
  _SpeedPainter(this.values, this.capacity, this.color, this.peak, this.fillArea);
  final List<double> values;
  final int capacity;
  final Color color;
  final double peak;
  final bool fillArea;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const inset = 4.0;
    final height = math.max(0.0, size.height - inset * 2);
    final segment = <Offset>[];
    void drawSegment() {
      if (segment.isEmpty) return;
      final line = Path()..moveTo(segment.first.dx, segment.first.dy);
      for (var i = 1; i < segment.length; i++) {
        final previous = segment[i - 1];
        final current = segment[i];
        final midX = (previous.dx + current.dx) / 2;
        line.cubicTo(midX, previous.dy, midX, current.dy, current.dx, current.dy);
      }
      final fill = Path.from(line)
        ..lineTo(segment.last.dx, size.height)
        ..lineTo(segment.first.dx, size.height)
        ..close();
      if (fillArea) {
        canvas.drawPath(
          fill,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color.withValues(alpha: 0.24), color.withValues(alpha: 0)],
            ).createShader(Offset.zero & size),
        );
      }
      canvas.drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
      if (segment.length == 1) canvas.drawCircle(segment.first, 2, Paint()..color = color);
      segment.clear();
    }

    for (var i = 0; i < values.length; i++) {
      final value = values[i];
      if (!value.isFinite || value < 0) {
        drawSegment();
        continue;
      }
      segment.add(
        Offset(size.width * (capacity - values.length + i) / (capacity - 1), inset + height * (1 - value / peak)),
      );
    }
    drawSegment();
  }

  @override
  bool shouldRepaint(covariant _SpeedPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.capacity != capacity ||
      oldDelegate.color != color ||
      oldDelegate.peak != peak ||
      oldDelegate.fillArea != fillArea;
}
