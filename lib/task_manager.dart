import 'package:flutter/foundation.dart';

import 'download_task.dart';
import 'task_status.dart';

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
  final Map<TaskKey, DownloadTask> _taskMap = {};

  /// 有序的 TaskKey 列表（按 createTime 倒序）
  final List<TaskKey> _orderedKeys = [];
  final Map<TaskKey, VoidCallback> _taskListeners = {};

  // 状态、名称和大小影响筛选或排序。速度和进度由各行自行刷新。
  void _observeTask(TaskKey key, DownloadTask task) {
    TaskStatus status = task.taskStatus;
    var name = task.name;
    var size = task.totalSize;
    void onChanged() {
      if (status == task.taskStatus && name == task.name && size == task.totalSize) return;
      status = task.taskStatus;
      name = task.name;
      size = task.totalSize;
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

  /// 从快照加载任务，并按创建时间倒序排列。
  void loadAll(List<DownloadTask> taskList) {
    _clearRecords();
    for (final task in taskList) {
      final key = task.key;
      if (key != null && !_taskMap.containsKey(key)) {
        _taskMap[key] = task;
        _orderedKeys.add(key);
        _observeTask(key, task);
      }
    }
    _orderedKeys.sort((left, right) => _taskMap[right]!.createTime.compareTo(_taskMap[left]!.createTime));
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
