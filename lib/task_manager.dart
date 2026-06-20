import 'package:flutter/foundation.dart';

import 'download_task.dart';

/// 下载任务数据管理器
///
/// 使用 ChangeNotifier + Map 方式管理下载任务数据。
/// - 内部使用 Map<String, DownloadTask> 以 infoHash 为键，支持 O(1) 查找
/// - 按创建时间倒序维护，新增/删除时保持顺序
/// - 数据变更（新增、删除、状态更新）自动触发 notifyListeners
/// - 页面持有 infoHash 集合，通过 getTasksByInfoHashes 获取对应数据展示
///
/// 启动时从数据库加载，后续添加/删除任务动态维护 map，
/// 下载状态信息变更后修改 map 中的数据，同时页面同步刷新。
class TaskManager extends ChangeNotifier {
  TaskManager._();

  static TaskManager? _instance;

  static TaskManager get instance => _instance ??= TaskManager._();

  /// 任务数据存储（infoHash -> DownloadTask）
  final Map<String, DownloadTask> _taskMap = {};

  /// 有序的 infoHash 列表（按 createTime 倒序）
  final List<String> _orderedKeys = [];

  // ========== 数据访问 ==========

  /// 获取所有任务（按创建时间倒序）
  List<DownloadTask> get tasks =>
      _orderedKeys.map((h) => _taskMap[h]).whereType<DownloadTask>().toList();

  /// 根据 infoHash 获取任务（O(1) 查找）
  DownloadTask? operator [](String infoHash) => _taskMap[infoHash];

  /// 根据 infoHash 集合获取任务列表（按创建时间倒序）
  ///
  /// 页面持有 infoHash 集合，调用此方法获取对应数据展示
  List<DownloadTask> getTasksByInfoHashes(Set<String> infoHashes) {
    return _orderedKeys
        .where((h) => infoHashes.contains(h))
        .map((h) => _taskMap[h])
        .whereType<DownloadTask>()
        .toList();
  }

  /// 任务数量
  int get length => _taskMap.length;

  /// 是否为空
  bool get isEmpty => _taskMap.isEmpty;

  /// 获取所有 infoHash 集合
  Set<String> get infoHashes => _taskMap.keys.toSet();

  /// 根据任务类型获取任务列表（按创建时间倒序）
  List<DownloadTask> getTasksByType(int taskType) {
    return _orderedKeys
        .where((h) => _taskMap[h]?.taskType == taskType)
        .map((h) => _taskMap[h])
        .whereType<DownloadTask>()
        .toList();
  }

  /// 根据任务类型集合获取任务列表（按创建时间倒序）
  ///
  /// 用于一个 handler 同时处理多种类型（如 torrent + magnet）的场景
  List<DownloadTask> getTasksByTypes(Set<int> taskTypes) {
    return _orderedKeys
        .where((h) => taskTypes.contains(_taskMap[h]?.taskType))
        .map((h) => _taskMap[h])
        .whereType<DownloadTask>()
        .toList();
  }

  /// 根据 infoHash 判断任务是否存在
  bool contains(String infoHash) => _taskMap.containsKey(infoHash);

  // ========== 数据操作 ==========

  /// 批量加载任务（从数据库加载时使用，保持 DB 的倒序排列）
  ///
  /// 数据库查询已按 addedTime DESC 排序，直接按顺序添加即可
  void loadAll(List<DownloadTask> taskList) {
    _taskMap.clear();
    _orderedKeys.clear();
    for (final task in taskList) {
      if (task.infoHash != null) {
        _taskMap[task.infoHash!] = task;
        _orderedKeys.add(task.infoHash!);
      }
    }
    notifyListeners();
  }

  /// 添加任务（插入到头部，因为新任务 createTime 最新）
  void addTask(DownloadTask task) {
    if (task.infoHash == null) return;
    _taskMap[task.infoHash!] = task;
    _orderedKeys.insert(0, task.infoHash!);
    notifyListeners();
  }

  /// 将已有任务移到列表最前面（更新排序位置）
  ///
  /// 用于已存在任务被重新添加时，将其前置到最新位置
  void moveToFront(String infoHash) {
    if (!_taskMap.containsKey(infoHash)) return;
    _orderedKeys.remove(infoHash);
    _orderedKeys.insert(0, infoHash);
    notifyListeners();
  }

  /// 删除任务
  void removeTask(String infoHash) {
    _taskMap.remove(infoHash);
    _orderedKeys.remove(infoHash);
    notifyListeners();
  }

  /// 更新任务数据（在回调中修改字段，完成后自动通知）
  void updateTask(String infoHash, void Function(DownloadTask) updater) {
    final task = _taskMap[infoHash];
    if (task == null) return;
    updater(task);
    notifyListeners();
  }

  /// 替换任务实例（保留原有顺序位置）
  void replaceTask(DownloadTask newTask) {
    if (newTask.infoHash == null) return;
    _taskMap[newTask.infoHash!] = newTask;
    // 顺序不变，无需更新 _orderedKeys
    notifyListeners();
  }

  /// 通知数据变更（直接修改 task 可变字段后调用）
  ///
  /// 适用于在外部直接修改了 DownloadTask 的可变字段后，
  /// 需要触发 UI 刷新的场景
  void notifyChanged() {
    notifyListeners();
  }

  /// 清空所有任务数据
  void clearTasks() {
    _taskMap.clear();
    _orderedKeys.clear();
    notifyListeners();
  }

  /// 销毁实例
  void destroy() {
    _taskMap.clear();
    _orderedKeys.clear();
    _instance = null;
    super.dispose();
  }
}
