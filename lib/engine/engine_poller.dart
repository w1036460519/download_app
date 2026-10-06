import 'dart:async';

import 'http/download_wrapper_binding.dart';

/// 引擎状态轮询器。
///
/// 以固定间隔拉取 dw_list_tasks 全量快照，交由调用方做对账更新。
///
/// 取代跨线程 FFI 回调的原因：C 端回调为借用指针语义（dw_progress_cb /
/// dw_log_cb 在引擎工作线程上同步调用，payload 仅在回调期间有效），
/// Dart 的 isolate-local 回调无法跨线程接收，NativeCallable.listener 又
/// 无法延长 payload 指针生命周期，均不可用；主动轮询在主 isolate 内
/// 同步完成取数与消费，彻底规避线程模型问题。
class EnginePoller {
  EnginePoller._();

  static final EnginePoller instance = EnginePoller._();

  Timer? _timer;

  /// 是否正在轮询
  bool get isRunning => _timer != null;

  /// 启动轮询（重复调用幂等）。
  ///
  /// [onRecords] 在主 isolate 内收到快照记录（已过滤空快照），
  /// 由调用方负责与本地任务表对账；抛出的异常在轮询器内吞掉，
  /// 引擎销毁 / FFI 异常不应拖垮 UI 循环。
  void start(
    void Function(List<DwFileRecordData> records) onRecords, {
    Duration interval = const Duration(seconds: 1),
  }) {
    if (_timer != null) return;

    void tick() {
      try {
        final records = DownloadWrapperBinding.listTasks();
        if (records.isNotEmpty) onRecords(records);
      } catch (_) {
        // 轮询失败静默重试
      }
    }

    tick(); // 启动即拉取一次，避免首帧等待一个周期
    _timer = Timer.periodic(interval, (_) => tick());
  }

  /// 停止轮询
  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
