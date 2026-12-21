import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;

import 'dart:ui';

import 'package:flutter/scheduler.dart';

import '../log_manager.dart';
import 'graphics_adapter.dart';

/// Flutter 分批回传帧数据。使用帧自身的时间戳，避免将回调批次间隔当成帧耗时。
class FrameWindow {
  final _ui = <int>[];
  final _raster = <int>[];
  final _total = <int>[];
  final _wait = <int>[];
  final _gap = <int>[];
  int? _previous;
  int _longGaps = 0;
  FrameTiming? _worst;

  void add(FrameTiming frame) {
    final vsync = frame.timestampInMicroseconds(FramePhase.vsyncStart);
    final previous = _previous;
    _previous = vsync;
    if (previous != null && vsync > previous) {
      final gap = vsync - previous;
      // Flutter 在静止时不请求帧。长间隔可能来自空闲，也可能来自严重卡顿。
      if (gap > 250000) {
        _longGaps++;
      } else {
        _gap.add(gap);
      }
    }
    _ui.add(frame.buildDuration.inMicroseconds);
    _raster.add(frame.rasterDuration.inMicroseconds);
    _wait.add(frame.vsyncOverhead.inMicroseconds);
    final total = frame.totalSpan.inMicroseconds;
    _total.add(total);
    if (_worst == null || total > _worst!.totalSpan.inMicroseconds) _worst = frame;
  }

  String? drain(double refreshRate) {
    if (_total.isEmpty) return null;
    final budget = 1000000 / (refreshRate.isFinite && refreshRate > 0 ? refreshRate : 60);
    String stats(List<int> values) {
      if (values.isEmpty) return '-';
      values.sort();
      String percentile(int p) => (values[(values.length * p + 99) ~/ 100 - 1] / 1000).toStringAsFixed(2);
      return [50, 95, 99, 100].map(percentile).join('/');
    }

    int over(List<int> times, double threshold) => times.where((v) => v > threshold).length;
    final worst = _worst!;
    final wallUs = worst.timestampInMicroseconds(FramePhase.rasterFinishWallTime);
    final line =
        'frames=${_total.length} budgetMs=${(budget / 1000).toStringAsFixed(2)} '
        'p50/95/99/maxMs ui=${stats(_ui)} raster=${stats(_raster)} wait=${stats(_wait)} '
        'total=${stats(_total)} gap=${stats(_gap)} gapsOver250ms=$_longGaps '
        'uiOver=${over(_ui, budget)} rasterOver=${over(_raster, budget)} '
        'totalOver16/33/100ms=${over(_total, 16000)}/${over(_total, 33000)}/${over(_total, 100000)} '
        'worstAt=${DateTime.fromMicrosecondsSinceEpoch(wallUs).toIso8601String()} '
        'worstUi/Raster/WaitUs=${worst.buildDuration.inMicroseconds}/${worst.rasterDuration.inMicroseconds}/${worst.vsyncOverhead.inMicroseconds}';
    for (final list in [_ui, _raster, _wait, _total, _gap]) {
      list.clear();
    }
    _longGaps = 0;
    _worst = null;
    return line;
  }
}

class RenderDiagnostics {
  static bool get _isWindows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  final _frames = FrameWindow();
  Timer? _timer;
  FlutterView? _view;

  static void mark(String event) {
    if (_isWindows) LogManager.instance.i('[PERF] event=$event');
  }

  void start(FlutterView view) {
    if (!_isWindows || _view != null) return;
    _view = view;
    SchedulerBinding.instance.addTimingsCallback(_record);
  }

  Future<void> logGraphicsAdapter() async {
    if (_view == null) return;
    final info = await graphicsAdapterInfo();
    if (_view != null) LogManager.instance.i('[GPU] $info');
  }

  void _record(List<FrameTiming> batch) {
    if (_view == null || batch.isEmpty) return;
    for (final frame in batch) {
      _frames.add(frame);
    }
    _timer ??= Timer(const Duration(seconds: 5), flush);
  }

  void flush() {
    _timer?.cancel();
    _timer = null;
    final view = _view;
    if (view == null) return;
    final hz = view.display.refreshRate;
    final summary = _frames.drain(hz);
    if (summary == null) return;
    final size = view.physicalSize;
    LogManager.instance.i(
      '[PERF] window=${size.width.round()}x${size.height.round()} '
      'dpr=${view.devicePixelRatio} hz=$hz $summary',
    );
  }

  void stop() {
    if (_view == null) return;
    SchedulerBinding.instance.removeTimingsCallback(_record);
    flush();
    _view = null;
  }
}
