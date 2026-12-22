import 'engine_http.dart';
import 'kernel_files.dart';
import 'kernel_tasks.dart';
import 'models/dw_result.dart';
import 'models/task_file.dart';
import 'models/task_snapshot.dart';

/// 选择对话框只能提交打开时对应的任务实例、布局版本和种子原始编号。
/// 路径仅供展示。真实路径分配、历史文件复用和并发冲突检查由 Rust 完成。
typedef BtSelection = ({TaskKey task, KernelId revision, List<TaskFile> files});
typedef TrackerUpdate = ({bool announce, String summary, bool rejected});

/// 同一站点可以同时出现在 v1、v2 里。内核只给出任务内的编号，不返回地址或凭据。
class BtTracker {
  BtTracker.fromJson(JsonObject row)
    : index = row['index'] as int,
      version = row['swarm'] as String,
      state = row['state'] as String,
      inFlight = row['in_flight'] as bool,
      elapsedMs = row['elapsed_ms'] as int?,
      nextAtMs = row['next_at_ms'] as int?,
      requests = row['requests'] as int,
      successes = row['successes'] as int,
      failures = row['failures'] as int,
      timeouts = row['timeouts'] as int,
      consecutiveFailures = row['consecutive_failures'] as int,
      peers = row['peers'] as int,
      receivedPeers = row['peers_received'] as int,
      acceptedPeers = row['peers_accepted'] as int,
      received = row['traffic']['received'] as int,
      sent = row['traffic']['sent'] as int;

  final int index;
  final String version, state;
  final bool inFlight;
  final int? elapsedMs, nextAtMs;
  final int requests, successes, failures, timeouts, consecutiveFailures;
  final int peers, receivedPeers, acceptedPeers;
  final int received, sent;
}

extension BtTasks on KernelTasks {
  KernelId _id(TaskKey key) {
    final id = key.kernelId;
    if (id == null || key.clientId != clientId || key.keyType != kKeyTypeBt) {
      throw const FormatException('BT 任务标识无效');
    }
    return id;
  }

  Future<DwResult<BtSelection>> selection(TaskKey key) async {
    final id = _id(key);
    final result = await http.call<BtSelection?>('v1/bt/selection', taskRef(id), (value) {
      if (value == null) return null;
      final row = value as JsonObject;
      if (kernelId(row['task_id']) != id) throw const FormatException('文件清单与任务不匹配');
      final files = torrentFiles(row);
      if (files.any((f) => f.selected == null || f.totalSize < 0) || !files.any((f) => f.selected!)) {
        throw const FormatException('文件清单缺少选择信息');
      }
      return (task: key, revision: kernelId(row['layout_revision']), files: List<TaskFile>.unmodifiable(files));
    });
    if (!result.isSuccess) return DwResult(code: result.code, message: result.message);
    if (result.data == null) return const DwResult(code: 3, message: '文件清单尚未就绪，请等待元数据解析完成');
    return DwResult(code: 0, data: result.data);
  }

  Future<DwResult<void>> selectFiles(BtSelection layout, Set<int> selected) async {
    final ids = layout.files.map((f) => f.fileIndex).where(selected.contains).toList();
    if (ids.isEmpty || ids.length != selected.length) return const DwResult(code: 3, message: '请选择有效文件');
    return http.call<void>(
      'v1/bt/selection/update',
      {
        ...taskRef(_id(layout.task)),
        'expected': [layout.revision.$1, layout.revision.$2],
        'selected': ids,
      },
      (data) {
        if (data != null) throw const FormatException('文件选择未确认');
      },
    );
  }

  Future<DwResult<List<BtTracker>>> trackers(TaskKey key) => http.call(
    'v1/bt/trackers',
    taskRef(_id(key)),
    (data) => (data as List).cast<JsonObject>().map(BtTracker.fromJson).toList(growable: false),
  );

  /// 地址按行交给内核校验、去重和追加。未改动的开关必须省略，避免覆盖并发设置。
  Future<DwResult<TrackerUpdate>> updateTrackers(TaskKey key, List<String> urls, bool? announce) async {
    if (urls.isEmpty && announce == null) return const DwResult(code: 3, message: '没有需要保存的更改');
    return http.call(
      'v1/bt/trackers/update',
      {...taskRef(_id(key)), if (urls.isNotEmpty) 'urls': urls, 'announce_after_complete': ?announce},
      (data) {
        final row = data as JsonObject;
        final summary = TaskSnapshot.trackerUpdateLabel(row);
        if (summary == null) throw const FormatException('Tracker 更新未确认');
        return (
          announce: row['announce_after_complete'] as bool,
          summary: summary,
          rejected: row['invalid'] != 0 || row['blocked'] != 0 || row['exceeded'] != 0,
        );
      },
    );
  }
}
