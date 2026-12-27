import 'dart:async';

import 'engine_http.dart';
import 'generated/engine.pb.dart' as pb;
import 'models/task_snapshot.dart';

/// 远端共用本机通知通道。每个页面独立合并读取，避免跨设备推进游标。
class RemoteSubscription {
  RemoteSubscription({
    required Stream<pb.Event> events,
    required this.localId,
    required this.remoteId,
    required this.read,
    required this.publish,
    required this.report,
    this.loadPermissions,
    this.onPermissions,
  }) {
    _events = events.listen(_event);
    refresh();
  }

  final String localId, remoteId;
  final Future<Set<String>> Function()? loadPermissions;
  final void Function(Set<String>)? onPermissions;
  final Future<List<TaskSnapshot>> Function(bool full) read;
  final void Function(List<TaskSnapshot>) publish;
  final void Function(String) report;
  late final StreamSubscription<pb.Event> _events;
  Timer? _retry;
  int _epoch = 0, _failures = 0;
  bool _busy = false, _dirty = false, _full = false, _closed = false, _offline = false;

  void _event(pb.Event e) {
    if (_closed) return;
    if (e.clientId == localId && e.kind == pb.Event_Kind.READY) {
      refresh();
      return;
    }
    if (e.clientId != remoteId) return;
    if (e.kind == pb.Event_Kind.OFFLINE) {
      _invalidate();
      _offline = true;
      onPermissions?.call(const {});
      report('设备离线');
    } else if (e.kind == pb.Event_Kind.READY || e.kind == pb.Event_Kind.PERMISSIONS) {
      refresh();
    } else if (!_offline && e.kind == pb.Event_Kind.CHANGED) {
      _dirty = true;
      if (_retry == null) unawaited(_drain());
    }
  }

  void _invalidate() {
    _epoch++;
    _retry?.cancel();
    _retry = null;
    _dirty = _full = false;
    _failures = 0;
  }

  void refresh() {
    if (_closed) return;
    _invalidate();
    _offline = false;
    onPermissions?.call(const {});
    _dirty = _full = true;
    unawaited(_drain());
  }

  Future<void> _drain() async {
    if (_busy) return;
    _busy = true;
    try {
      while (!_closed && _dirty && _retry == null) {
        final epoch = _epoch;
        final full = _full;
        _dirty = _full = false;
        late final List<TaskSnapshot> items;
        try {
          if (full && loadPermissions != null) {
            final rights = await loadPermissions!();
            if (epoch != _epoch) continue;
            onPermissions?.call(rights);
            if (!rights.contains('view')) {
              _dirty = false;
              publish(const []);
              report('对方未授权查看任务');
              continue;
            }
          }
          items = await read(full);
        } catch (error) {
          if (epoch != _epoch) continue;
          if (full) onPermissions?.call(const {});
          if (error is EngineRequestError && error.code == 2 && _failures < 3) {
            _dirty = _full = true;
            _retry = Timer(Duration(seconds: 1 << _failures++), () {
              _retry = null;
              unawaited(_drain());
            });
            report('连接暂时中断，正在重试');
          } else {
            _dirty = false;
            report('无法读取任务，请检查连接和查看权限。');
          }
          continue;
        }
        if (epoch != _epoch) continue;
        _failures = 0;
        publish(items);
      }
    } finally {
      _busy = false;
    }
  }

  void dispose() {
    _closed = true;
    _invalidate();
    unawaited(_events.cancel());
  }
}
