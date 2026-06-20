import 'download_task.dart';

/// 任务处理器抽象接口
/// 不同类型的下载任务（Torrent、HTTP等）需要实现此接口
abstract class TaskHandler {
  /// 主要任务类型（用于单类型 handler 的场景）
  int get taskType;

  /// 处理器支持的全部任务类型集合
  ///
  /// 默认仅包含 [taskType] 自身。处理多种类型的 handler（如 Torrent + Magnet）
  /// 可重写此方法以注册到多个 taskType 键下。
  Set<int> get taskTypes => {taskType};

  /// 初始化处理器
  Future<void> initialize();

  /// 销毁处理器
  void destroy();

  /// 创建任务
  Future<Set<String>> createTasks(
    List<String> sources,
    String savePath, {
    List<String>? trackers,
  });

  /// 暂停任务
  Future<void> pauseTask(DownloadTask task);

  /// 将任务加入队列（等待下载调度）
  /// Torrent 实现：设置状态为 queued 并更新数据库
  /// HTTP 不实现，空方法
  Future<void> enqueueTask(DownloadTask task);

  /// 恢复任务（真实开始下载，由调度器调用）
  /// [trackers] 可选的额外 tracker URL 列表（仅 Torrent 类型支持）
  /// 返回 true=成功，false=失败
  Future<bool> resumeTask(DownloadTask task, {List<String>? trackers});

  /// 删除任务
  Future<void> deleteTask(DownloadTask task, {bool deleteFiles = false});

  /// 加载任务到会话（从数据库恢复时调用）
  Future<bool> loadTask(int id);

  /// 从数据库 Map 创建任务实例
  DownloadTask? createFromMap(Map<String, dynamic> map);
}
