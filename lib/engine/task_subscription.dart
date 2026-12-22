import 'dart:async';

import 'engine_http.dart';
import 'kernel_tasks.dart';
import 'models/dw_result.dart';
import 'models/task_snapshot.dart';

/// 每个引擎会话只开一条事件流。ready 后补齐快照，changed 仅表示游标后可能有变化。
/// 请求处理中收到任意次通知都记为一次补读，不丢掉最新进度，也不堆积请求。
class TaskSubscription {
  TaskSubscription({
    required this.http,
    required this.synchronize,
    required this.onChange,
    required this.onReload,
    this.expireRates,
    this.onRatesExpired,
  });
  final EngineHttp http;
  final Future<TaskBatch> Function(bool reconnect) synchronize;
  final void Function(TaskSnapshot) onChange;
  final void Function(List<TaskSnapshot>) onReload;
  final TaskSnapshot? Function(TaskSnapshot last)? expireRates;
  final void Function(TaskKey key)? onRatesExpired;
  final _expiry = <TaskKey, Timer>{};
  final _started = Completer<void>();
  final _uptime = Stopwatch();
  Map<TaskKey, TaskSnapshot> _previous = {};
  TaskBatch? _publishing;
  StreamSubscription<TaskSignal>? _wire;
  Completer<void>? _abort;
  Timer? _handshake, _retry;
  int _generation = 0, _delay = 1;
  bool _ready = false, _reload = false, _dirty = false, _busy = false, _stopped = false;
  bool _warned = false;

  DwResult<TaskDetails>? currentDetail(TaskKey key) => _publishing?.detail(key);

  Future<void> start() {
    if (_generation == 0 && !_stopped) _connect();
    return _started.future;
  }

  void _connect() {
    final generation = ++_generation;
    final abort = _abort = Completer<void>();
    _ready = false;
    _uptime
      ..reset()
      ..start();
    _handshake = Timer(const Duration(seconds: 8), () => _lost(generation));
    _wire = http
        .taskEvents(abort.future)
        .listen(
          (signal) {
            if (_stopped || generation != _generation) return;
            if (signal == TaskSignal.ready && !_ready) {
              _handshake?.cancel();
              _ready = _reload = true;
            } else if (signal != TaskSignal.changed || !_ready) {
              _lost(generation);
              return;
            }
            _dirty = true;
            unawaited(_drain());
          },
          onError: (Object _) => _lost(generation),
          onDone: () => _lost(generation),
          cancelOnError: true,
        );
  }

  Future<void> _drain() async {
    if (_busy) return;
    _busy = true;
    try {
      while (!_stopped && _ready && _dirty) {
        final generation = _generation;
        final full = _reload;
        _dirty = _reload = false;
        try {
          // 首次连接复用配置分享策略时取得的游标。断线重连后重新建立完整快照。
          final batch = await synchronize(full && generation > 1);
          if (_stopped || generation != _generation) continue;
          _publish(batch, full);
          if (!_started.isCompleted) _started.complete();
          if (!full || _uptime.elapsed.inSeconds >= 30) _delay = 1;
          _warned = false;
        } catch (_) {
          _lost(generation);
        }
      }
    } finally {
      _busy = false;
    }
  }

  /// 只有当前显示非零速率的任务需要一次性失效通知。不会重读详情或调用任何内核接口。
  void _trackRate(TaskSnapshot item) {
    if (expireRates == null) return;
    final key = item.key;
    _expiry.remove(key)?.cancel();
    if (item.downloadRate <= 0 && item.uploadRate <= 0) return;
    _expiry[key] = Timer(const Duration(seconds: 2), () {
      _expiry.remove(key);
      if (_stopped || !identical(_previous[key], item)) return;
      final expired = expireRates!(item);
      if (expired == null) return;
      _previous[key] = expired;
      onRatesExpired?.call(key);
    });
  }

  void _clearRates() {
    for (final timer in _expiry.values) {
      timer.cancel();
    }
    _expiry.clear();
  }

  void _publish(TaskBatch batch, bool full) {
    // 只有共享通道的计数发生变化，保留任务快照和当前速率样本。
    if (!full && batch.unchanged) return;
    final next = {for (final item in batch.items) item.key: item};
    _publishing = batch;
    try {
      if (full) {
        _clearRates();
        batch.items.forEach(_trackRate);
        onReload(batch.items);
      } else {
        for (final key in _previous.keys) {
          if (_stopped) return;
          if (!next.containsKey(key)) {
            _expiry.remove(key)?.cancel();
            onChange(TaskSnapshot.deleted(key));
          }
        }
        for (final item in batch.items) {
          if (_stopped) return;
          if (!identical(_previous[item.key], item)) {
            _trackRate(item);
            onChange(item);
          }
        }
      }
      if (!_stopped) _previous = next;
    } finally {
      _publishing = null;
    }
  }

  void _lost(int generation) {
    if (_stopped || generation != _generation) return;
    _disconnect();
    if (!_warned) http.onWarning?.call('[任务同步] 事件连接中断，保留列表并重新订阅');
    _warned = true;
    _retry = Timer(Duration(seconds: _delay), _connect);
    _delay = (_delay * 2).clamp(1, 30);
  }

  void _disconnect() {
    ++_generation;
    _ready = _dirty = _reload = false;
    _handshake?.cancel();
    _abort?.complete();
    _abort = null;
    _wire?.cancel().ignore();
    _wire = null;
  }

  void stop() {
    if (_stopped) return;
    _stopped = true;
    _clearRates();
    _retry?.cancel();
    _disconnect();
    _previous = {};
    if (!_started.isCompleted) _started.complete();
  }
}
