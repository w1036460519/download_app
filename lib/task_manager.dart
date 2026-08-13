import 'package:flutter/foundation.dart';

import 'download_task.dart';

/// 下载任务数据管理器
///
/// 使用 ChangeNotifier + Map 方式管理下载任务数据。
/// - 内部使用 `Map<TaskKey, DownloadTask>` 以复合键（keyType + naturalKey）为键，O(1) 查找
/// - 按创建时间倒序维护，新增/删除时保持顺序
/// - 数据变更（新增、删除、状态更新）自动触发 notifyListeners
/// - 页面持有 TaskKey 集合，通过 getTasksByIds 获取对应数据展示
///
/// 启动时从数据库加载，后续添加/删除任务动态维护 map，
/// 下载状态信息变更后修改 map 中的数据，同时页面同步刷新。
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
  List<DownloadTask> get tasks =>
      _orderedKeys.map((k) => _taskMap[k]).whereType<DownloadTask>().toList();

  /// 根据 TaskKey 获取任务（O(1) 查找）
  DownloadTask? operator [](TaskKey key) => _taskMap[key];

  /// 通过 naturalKey 字符串获取任务（O(N) 扫描；同协议下唯一）
  ///
  /// UI 层（选择状态、播放器导航）以 naturalKey 字符串作为标识使用，
  /// 不必先构造 TaskKey。HTTP 任务的 naturalKey 是 url，BT 任务的是
  /// info_hash——两者不会跨类型碰撞。
  DownloadTask? byNaturalKey(String naturalKey) {
    for (final k in _orderedKeys) {
      if (k.naturalKey == naturalKey) return _taskMap[k];
    }
    return null;
  }

  /// 根据 TaskKey 集合获取任务列表（按创建时间倒序）
  ///
  /// 页面持有 TaskKey 集合，调用此方法获取对应数据展示
  List<DownloadTask> getTasksByKeys(Iterable<TaskKey> keys) {
    final keySet = keys is Set<TaskKey> ? keys : keys.toSet();
    return _orderedKeys
        .where(keySet.contains)
        .map((k) => _taskMap[k])
        .whereType<DownloadTask>()
        .toList();
  }

  /// 兼容旧 API：通过 naturalKey 字符串集合获取任务列表
  List<DownloadTask> getTasksByIds(Iterable<String> naturalKeys) {
    final idSet = naturalKeys.toSet();
    return _orderedKeys
        .where((k) => idSet.contains(k.naturalKey))
        .map((k) => _taskMap[k])
        .whereType<DownloadTask>()
        .toList();
  }

  /// 任务数量
  int get length => _taskMap.length;

  /// 是否为空
  bool get isEmpty => _taskMap.isEmpty;

  /// 获取所有 TaskKey 集合
  Set<TaskKey> get keys => _taskMap.keys.toSet();

  /// 兼容旧 API：获取所有 naturalKey 字符串集合
  Set<String> get ids => _taskMap.keys.map((k) => k.naturalKey).toSet();

  /// 根据任务类型获取任务列表（按创建时间倒序）
  List<DownloadTask> getTasksByType(int taskType) {
    return _orderedKeys
        .where((k) => _taskMap[k]?.taskType == taskType)
        .map((k) => _taskMap[k])
        .whereType<DownloadTask>()
        .toList();
  }

  /// 根据任务类型集合获取任务列表（按创建时间倒序）
  ///
  /// 用于一个 handler 同时处理多种类型（如 torrent + magnet）的场景
  List<DownloadTask> getTasksByTypes(Set<int> taskTypes) {
    return _orderedKeys
        .where((k) => taskTypes.contains(_taskMap[k]?.taskType))
        .map((k) => _taskMap[k])
        .whereType<DownloadTask>()
        .toList();
  }

  /// 根据 TaskKey 判断任务是否存在
  bool contains(TaskKey key) => _taskMap.containsKey(key);

  /// 兼容旧 API：通过 naturalKey 字符串判断任务是否存在
  bool containsId(String naturalKey) => byNaturalKey(naturalKey) != null;

  // ========== 数据操作 ==========

  /// 批量加载任务（从数据库加载时使用，保持 DB 的倒序排列）
  ///
  /// 数据库查询已按 addedTime DESC 排序，直接按顺序添加即可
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

  /// 添加任务（插入到头部，因为新任务 createTime 最新）
  void addTask(DownloadTask task) {
    if (task.key == null) return;
    _taskMap[task.key!] = task;
    _orderedKeys.insert(0, task.key!);
    notifyListeners();
  }

  /// 将已有任务移到列表最前面（更新排序位置）
  ///
  /// 用于已存在任务被重新添加时，将其前置到最新位置
  void moveToFront(TaskKey key) {
    if (!_taskMap.containsKey(key)) return;
    _orderedKeys.remove(key);
    _orderedKeys.insert(0, key);
    notifyListeners();
  }

  /// 兼容旧 API：通过 naturalKey 字符串将任务前移
  void moveToFrontById(String naturalKey) {
    final task = byNaturalKey(naturalKey);
    if (task?.key == null) return;
    moveToFront(task!.key!);
  }

  /// 删除任务
  void removeTask(TaskKey key) {
    _taskMap.remove(key);
    _orderedKeys.remove(key);
    notifyListeners();
  }

  /// 兼容旧 API：通过 naturalKey 字符串删除任务
  void removeTaskById(String naturalKey) {
    final task = byNaturalKey(naturalKey);
    if (task?.key == null) return;
    removeTask(task!.key!);
  }

  /// 更新任务数据（在回调中修改字段，完成后自动通知）
  void updateTask(TaskKey key, void Function(DownloadTask) updater) {
    final task = _taskMap[key];
    if (task == null) return;
    updater(task);
    notifyListeners();
  }

  /// 兼容旧 API：通过 naturalKey 字符串更新任务
  void updateTaskById(String naturalKey, void Function(DownloadTask) updater) {
    final task = byNaturalKey(naturalKey);
    if (task?.key == null) return;
    updateTask(task!.key!, updater);
  }

  /// 替换任务实例（保留原有顺序位置）
  void replaceTask(DownloadTask newTask) {
    if (newTask.key == null) return;
    _taskMap[newTask.key!] = newTask;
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
