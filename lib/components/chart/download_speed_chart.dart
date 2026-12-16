import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:fl_chart/fl_chart.dart';

import '../../utils/format_util.dart';
import '../../utils/app_colors.dart';

/// 传输速率采样图，数据单位为字节/秒。
/// 未知采样保留横轴位置，不绘制数据点。
class DownloadSpeedChart extends StatefulWidget {
  const DownloadSpeedChart({
    super.key,
    required this.samples,
    this.height = 120,
    this.compactTooltip = false,
    this.color,
    this.completed = false,
    this.uploadSamples = const [],
    this.uploadColor,
  });

  final List<double> samples;
  final List<double> uploadSamples;
  final Color? uploadColor;
  final double height;
  final bool compactTooltip;
  final Color? color;
  final bool completed;

  @override
  State<DownloadSpeedChart> createState() => _DownloadSpeedChartState();
}

class _DownloadSpeedChartState extends State<DownloadSpeedChart> {
  static const _capacity = 50;
  static const _totalSlots = _capacity * 2;
  late List<double> _values;
  late List<double> _uploads;
  Widget? _chart;

  @override
  void initState() {
    super.initState();
    _updateWindow();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _chart = null;
  }

  @override
  void didUpdateWidget(covariant DownloadSpeedChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.completed != oldWidget.completed ||
        !listEquals(widget.samples, oldWidget.samples) ||
        !listEquals(widget.uploadSamples, oldWidget.uploadSamples)) {
      _updateWindow();
      _chart = null;
    } else if (widget.color != oldWidget.color ||
        widget.uploadColor != oldWidget.uploadColor ||
        widget.compactTooltip != oldWidget.compactTooltip ||
        widget.height != oldWidget.height) {
      _chart = null;
    }
  }

  void _updateWindow() {
    final downloads = widget.samples;
    final uploads = widget.uploadSamples;
    double rateAt(List<double> series, int index) => index < series.length ? series[index] : -1;
    // 前半段按进度归档，后半段右对齐。未知大小的任务可能只有实时采样。
    final archived =
        widget.completed && downloads.length == _totalSlots && downloads.take(_capacity).any((value) => value >= 0);
    final end = archived ? _capacity : _totalSlots;
    var start = end - _capacity;
    while (start < end && rateAt(downloads, start) < 0 && rateAt(uploads, start) < 0) {
      start++;
    }
    _values = [for (var i = start; i < end; i++) rateAt(downloads, i)];
    _uploads = [for (var i = start; i < end; i++) rateAt(uploads, i)];
  }

  // 进度通知比速率采样频繁。保留同一份曲线和提示配置，避免无变化时重复构造 FlSpot。
  @override
  Widget build(BuildContext context) => _chart ??= _buildChart(context);

  Widget _buildChart(BuildContext context) {
    final colors = AppColors(context);
    final values = _values;
    final uploads = _uploads;
    final tint = CupertinoDynamicColor.resolve(widget.color ?? colors.downloadData, context);
    final green = CupertinoDynamicColor.resolve(widget.uploadColor ?? colors.uploadData, context);
    final count = values.length;
    final hasDownloads = values.any((value) => value >= 0);
    final hasUploads = uploads.any((value) => value >= 0);
    final available = hasDownloads || hasUploads;
    final maxRate = math.max(values.fold<double>(0, math.max), uploads.fold<double>(0, math.max));

    LineChartBarData series(List<double> rates, Color lineColor) => LineChartBarData(
      spots: [
        for (var i = 0; i < rates.length; i++)
          rates[i] < 0 ? FlSpot.nullSpot : FlSpot(count == 1 ? 0.5 : i.toDouble(), rates[i]),
      ],
      color: lineColor,
      barWidth: 2,
      isCurved: true,
      curveSmoothness: 0.2,
      preventCurveOverShooting: true,
      dotData: FlDotData(
        checkToShowDot: (spot, _) {
          final i = spot.x.toInt();
          return (i == 0 || rates[i - 1] < 0) && (i + 1 == count || rates[i + 1] < 0);
        },
      ),
      belowBarData: BarAreaData(
        show: true,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [lineColor.withValues(alpha: 0.2), lineColor.withValues(alpha: 0)],
        ),
      ),
    );

    return Semantics(
      label: available ? '传输速率趋势，$count 个采样位置' : '传输速率趋势，暂无数据',
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: available
            ? RepaintBoundary(
                child: LineChart(
                  LineChartData(
                    minX: 0,
                    maxX: math.max(1, count - 1).toDouble(),
                    minY: 0,
                    maxY: maxRate == 0 ? 1 : maxRate,
                    borderData: FlBorderData(show: false),
                    gridData: const FlGridData(show: false),
                    titlesData: const FlTitlesData(show: false),
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        getTooltipColor: (_) => colors.elevatedSurface,
                        tooltipPadding: widget.compactTooltip
                            ? const EdgeInsets.symmetric(horizontal: 8, vertical: 5)
                            : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        tooltipBorder: BorderSide(color: colors.separator, width: 0.5),
                        fitInsideHorizontally: true,
                        fitInsideVertically: true,
                        getTooltipItems: (spots) => [
                          for (final spot in spots)
                            LineTooltipItem(
                              '${spot.barIndex == 0 && hasDownloads ? '下载' : '上传'} ${FormatUtil.speed(spot.y.round())}',
                              TextStyle(
                                color: spot.bar.color,
                                fontSize: widget.compactTooltip ? 12 : null,
                                fontWeight: widget.compactTooltip ? FontWeight.w500 : FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                    ),
                    lineBarsData: [if (hasDownloads) series(values, tint), if (hasUploads) series(uploads, green)],
                  ),
                  duration: Duration.zero,
                ),
              )
            : Center(
                child: Text('暂无速率数据', style: TextStyle(fontSize: 13, color: colors.secondary)),
              ),
      ),
    );
  }
}
