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

extension BtTasks on KernelTasks {
  static String? _trackerUpdateLabel(Object? data) => switch (data) {
    {
      'added': int added,
      'duplicated': int duplicate,
      'invalid': int invalid,
      'blocked': int blocked,
      'exceeded': int exceeded,
      'total': int total,
    } =>
      '新增 $added，重复 $duplicate，无效 $invalid，策略拒绝 $blocked，超限 $exceeded，合计 $total',
    _ => null,
  };

  KernelId _id(TaskKey key) {
    final id = key.kernelId;
    if (id == null || key.clientId != clientId || key.keyType != kKeyTypeBt) {
      throw const FormatException('BT 任务标识无效');
    }
    return id;
  }

  Future<DwResult<BtSelection>> selection(TaskKey key) async {
    final id = _id(key);
    final result = await http.call<BtSelection?>('bt/selection', taskRef(id), (value) {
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
      'bt/selection/update',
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

  /// 地址按行交给内核校验、去重和追加。未改动的开关必须省略，避免覆盖并发设置。
  Future<DwResult<TrackerUpdate>> updateTrackers(TaskKey key, List<String> urls, bool? announce) async {
    if (urls.isEmpty && announce == null) return const DwResult(code: 3, message: '没有需要保存的更改');
    return http.call(
      'bt/trackers/update',
      {...taskRef(_id(key)), if (urls.isNotEmpty) 'urls': urls, 'announce_after_complete': ?announce},
      (data) {
        final row = data as JsonObject;
        final summary = _trackerUpdateLabel(row);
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
