import 'dart:async';

import 'engine_http.dart';
import 'kernel_tasks.dart';
import 'models/dw_result.dart';
import 'models/task_snapshot.dart';

/// 每个引擎会话只开一条事件流。ready 后补齐快照，changed 仅表示游标后可能有变化。
/// 请求处理中收到任意次通知都记为一次补读，不丢掉最新进度，也不堆积请求。
class TaskSubscription {
  TaskSubscription({required this.http, required this.synchronize, required this.onChange, required this.onReload});
  final EngineHttp http;
  final Future<TaskBatch> Function(bool reconnect) synchronize;
  final void Function(TaskSnapshot) onChange;
  final void Function(List<TaskSnapshot>) onReload;
  final _started = Completer<void>();
  final _uptime = Stopwatch();
  Map<TaskKey, TaskSnapshot> _previous = {};
  List<TaskSnapshot>? _lastPublished;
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

  /// 从后台回来后不依赖旧连接报告断开。新通道 READY 后只补读快照。
  void resume() {
    if (_stopped || _generation == 0 || (!_ready && _retry == null)) return;
    _retry?.cancel();
    _retry = null;
    _delay = 1;
    _disconnect();
    _connect();
  }

  void _connect() {
    _retry = null;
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

  void _publish(TaskBatch batch, bool full) {
    // 只有共享通道的计数发生变化，保留任务快照和当前速率样本。
    // 手动读取也可能提前推进游标，只有本订阅已经发布过相同快照时才可以跳过。
    if (!full && identical(batch.items, _lastPublished)) return;
    final next = {for (final item in batch.items) item.key: item};
    _publishing = batch;
    try {
      if (full) {
        onReload(batch.items);
      } else {
        for (final key in _previous.keys) {
          if (_stopped) return;
          if (!next.containsKey(key)) {
            onChange(TaskSnapshot.deleted(key));
          }
        }
        for (final item in batch.items) {
          if (_stopped) return;
          if (!identical(_previous[item.key], item)) {
            onChange(item);
          }
        }
      }
      if (!_stopped) {
        _previous = next;
        _lastPublished = batch.items;
      }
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
    _retry?.cancel();
    _disconnect();
    _previous = {};
    _lastPublished = null;
    if (!_started.isCompleted) _started.complete();
  }
}
