import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../utils/format_util.dart';
import '../../utils/app_colors.dart';

/// 传输速率采样图，数据单位为字节/秒。
/// 跳过未知采样，其余采样按顺序连接。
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

  List<double> _validSamples(List<double> source, int limit) {
    final values = source.where((value) => value.isFinite && value >= 0).toList(growable: false);
    return values.skip(math.max(0, values.length - limit)).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    final limit = math.max(2, capacity);
    final values = _validSamples(samples, limit);
    final tint = CupertinoDynamicColor.resolve(color ?? colors.downloadData, context);
    final uploads = _validSamples(uploadSamples, limit);
    final green = CupertinoDynamicColor.resolve(uploadColor ?? colors.uploadData, context);
    final valid = [...values, ...uploads];
    final double maxRate = valid.fold<double>(0, math.max);
    final double step = math.pow(10, (math.log(math.max(1, maxRate / 2)) / math.ln10).floor()).toDouble();
    final double peak = math.max(2 * step, (maxRate * 1.08 / (2 * step)).ceil() * 2 * step);
    final int count = math.max(values.length, uploads.length);
    final bool available = valid.isNotEmpty;
    return Semantics(
      label: available ? '传输速率趋势，最近 $count 个采样点' : '传输速率趋势，暂无数据',
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: available
            ? Row(
                children: [
                  Expanded(
                    child: CustomPaint(
                      painter: _SpeedPainter(values, count, tint, peak, colors.separator),
                      foregroundPainter: _SpeedPainter(uploads, count, green, peak),
                      size: Size.infinite,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final double rate in [peak, peak / 2, 0.0])
                        Text(FormatUtil.speed(rate.round()), style: TextStyle(color: colors.secondary, fontSize: 10)),
                    ],
                  ),
                ],
              )
            : Center(
                child: Text(
                  '暂无速率数据',
                  style: TextStyle(fontSize: 13, color: colors.secondary),
                ),
              ),
      ),
    );
  }
}

class _SpeedPainter extends CustomPainter {
  _SpeedPainter(this.values, this.count, this.color, this.peak, [this.gridColor]);
  final List<double> values;
  final int count;
  final Color color;
  final double peak;
  final Color? gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const inset = 6.0;
    final height = math.max(0.0, size.height - inset * 2);
    final double width = math.max(0, size.width - inset * 2);
    if (gridColor case final Color grid) {
      final Paint gridPaint = Paint()..color = grid;
      for (final double ratio in [0, 0.5, 1]) {
        final double y = inset + height * ratio;
        canvas.drawLine(Offset(inset, y), Offset(inset + width, y), gridPaint);
      }
    }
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
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: 0.16), color.withValues(alpha: 0)],
          ).createShader(Offset.zero & size),
      );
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
      segment.add(
        Offset(
          inset + width * (count <= 1 ? 0.5 : (count - values.length + i) / (count - 1)),
          inset + height * (1 - value / peak),
        ),
      );
    }
    drawSegment();
  }

  @override
  bool shouldRepaint(covariant _SpeedPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.count != count ||
      oldDelegate.color != color ||
      oldDelegate.peak != peak ||
      oldDelegate.gridColor != gridColor;
}
