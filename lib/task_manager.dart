import 'package:flutter/foundation.dart';

import 'download_task.dart';
import 'task_status.dart';

typedef PreparedTasks = ({Map<TaskKey, DownloadTask> tasks, List<TaskKey> keys});

/// 下载任务数据管理器
///
/// 使用 ChangeNotifier + Map 方式管理下载任务数据。
/// 内部使用 `Map<TaskKey, DownloadTask>` 以三元组键为键，O(1) 查找；
/// 按创建时间倒序维护，数据变更自动触发 notifyListeners。
class TaskManager extends ChangeNotifier {
  TaskManager._();

  static TaskManager? _instance;

  static TaskManager get instance => _instance ??= TaskManager._();

  /// 任务数据存储（TaskKey -> DownloadTask）
  Map<TaskKey, DownloadTask> _taskMap = {};

  /// 有序的 TaskKey 列表（按 createTime 倒序）
  List<TaskKey> _orderedKeys = [];
  final Map<TaskKey, VoidCallback> _taskListeners = {};

  /// 速率和已写入量单独驱动汇总栏，不要求整个列表重建。
  final _transferRevision = ValueNotifier<int>(0);
  ValueListenable<int> get transferRevision => _transferRevision;

  // 列表只监听排序、筛选和静态列依赖的字段。进度、速度、已下载量由各行局部刷新。
  void _observeTask(TaskKey key, DownloadTask task) {
    (TaskStatus, String, int, bool, String) rowState() =>
        (task.taskStatus, task.name, task.totalSize, task.isDirectory, task.extension);
    var previous = rowState();
    void onChanged() {
      if (!_restoring) _transferRevision.value++;
      final current = rowState();
      if (previous == current) return;
      previous = current;
      notifyListeners();
    }

    _taskListeners[key] = onChanged;
    task.addListener(onChanged);
  }

  void _clearRecords() {
    for (final entry in _taskListeners.entries) {
      _taskMap[entry.key]?.removeListener(entry.value);
    }
    _taskListeners.clear();
    _taskMap.clear();
    _orderedKeys.clear();
  }

  // ========== 数据访问 ==========

  /// 获取所有任务（按创建时间倒序）
  List<DownloadTask> get tasks => _orderedKeys.map((k) => _taskMap[k]).whereType<DownloadTask>().toList();

  /// 根据 TaskKey 获取任务（O(1) 查找）
  DownloadTask? operator [](TaskKey key) => _taskMap[key];

  /// 通过 naturalKey 字符串获取任务
  DownloadTask? byNaturalKey(String naturalKey) {
    for (final k in _orderedKeys) {
      if (k.naturalKey == naturalKey) return _taskMap[k];
    }
    return null;
  }

  // ========== 数据操作 ==========

  /// 按创建时间插入单个任务。
  void addTask(DownloadTask task) {
    final key = task.key;
    if (key == null || _taskMap.containsKey(key)) return;
    final index = _orderedKeys.indexWhere((existing) => !_taskMap[existing]!.createTime.isAfter(task.createTime));
    _taskMap[key] = task;
    _orderedKeys.insert(index == -1 ? _orderedKeys.length : index, key);
    _observeTask(key, task);
    notifyListeners();
  }

  static PreparedTasks prepare(Iterable<DownloadTask> tasks) {
    final records = <TaskKey, DownloadTask>{};
    for (final task in tasks) {
      final key = task.key;
      if (key != null) records.putIfAbsent(key, () => task);
    }
    final keys = records.keys.toList()
      ..sort((left, right) => records[right]!.createTime.compareTo(records[left]!.createTime));
    return (tasks: records, keys: keys);
  }

  void loadAll(List<DownloadTask> taskList) => install(prepare(taskList));

  bool _restoring = false;

  @override
  void notifyListeners() {
    if (!_restoring) super.notifyListeners();
  }

  /// 先接管任务索引，再按到达顺序回放恢复期间的事件，列表仅刷新一次。
  void install(PreparedTasks prepared, {VoidCallback? replay}) {
    _clearRecords();
    _taskMap = prepared.tasks;
    _orderedKeys = prepared.keys;
    _taskMap.forEach(_observeTask);
    _restoring = true;
    try {
      replay?.call();
    } finally {
      _restoring = false;
    }
    notifyListeners();
  }

  /// 删除任务
  void removeTask(TaskKey key) {
    final VoidCallback? listener = _taskListeners.remove(key);
    final DownloadTask? task = _taskMap.remove(key);
    if (listener != null) task?.removeListener(listener);
    _orderedKeys.remove(key);
    notifyListeners();
  }

  /// 清空所有任务数据
  void clearTasks() {
    _clearRecords();
    notifyListeners();
  }
}
