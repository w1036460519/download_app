import 'package:flutter/foundation.dart';

import 'download_task.dart';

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

  /// 添加单个任务（插入到列表头部，保持倒序）
  void addTask(DownloadTask task) {
    if (task.key == null) return;
    // 已存在则跳过，避免重复添加
    if (_taskMap.containsKey(task.key)) return;
    _taskMap[task.key!] = task;
    _orderedKeys.insert(0, task.key!);
    notifyListeners();
  }

  /// 批量加载任务（从快照加载时使用，保持倒序排列）
  void loadAll(List<DownloadTask> taskList) {
    _taskMap.clear();
    _orderedKeys.clear();
    for (final task in taskList) {
      if (task.key != null) {
        _taskMap[task.key!] = task;
        _orderedKeys.add(task.key!);
      }
    }
    notifyListeners();
  }

  /// 删除任务
  void removeTask(TaskKey key) {
    _taskMap.remove(key);
    _orderedKeys.remove(key);
    notifyListeners();
  }

  /// 清空所有任务数据
  void clearTasks() {
    _taskMap.clear();
    _orderedKeys.clear();
    notifyListeners();
  }
}
