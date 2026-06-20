import 'database_manager.dart';
import 'engine/http/http_download_task.dart';
import 'engine/magnet/magnet_download_task.dart';
import 'task_part.dart';
import 'task_status.dart';

export 'engine/http/http_download_task.dart';
export 'engine/magnet/magnet_download_task.dart';
export 'task_part.dart';

/// 下载任务基类（用于列表展示）
///
/// 包含通用展示字段、文件路径、任务标识和分片进度。
/// 具体协议类型通过继承扩展：
/// - [HttpDownloadTask] — HTTP 下载特有字段
/// - [MagnetDownloadTask] — Magnet / Torrent 下载特有字段
class DownloadTask {
  // ========== 标识字段 ==========

  /// 数据库自增 ID
  final int? id;

  /// 任务名称
  final String name;

  /// 任务类型（见 [DownloadTaskType]）
  final int taskType;

  /// 任务唯一键（HTTP = URL，Torrent = info_hash）
  final String? infoHash;

  /// 保存目录
  final String savePath;

  /// 文件名
  String? filename;

  /// 创建时间
  final DateTime createTime;

  // ========== 展示字段 ==========

  /// 任务状态
  TaskStatus taskStatus;

  /// 总进度 (0.0 - 1.0)；-1.0 表示未知
  double progress;

  /// 总大小（字节）；-1 表示未知
  int totalSize;

  /// 已完成大小（字节）；-1 表示未知
  int totalDone;

  // ========== 运行时字段（不持久化） ==========

  /// 下载速度（字节/秒）；-1 表示未知
  int downloadRate;

  /// 上传速度（字节/秒）；-1 表示未知
  int uploadRate;

  /// 各分片进度列表（用于 UI 子进度条，带索引支持精确重建）
  List<DownloadPartTask> taskParts;

  // ========== 构造 ==========

  DownloadTask({
    this.id,
    required this.name,
    required this.taskType,
    this.infoHash,
    required this.savePath,
    this.filename,
    DateTime? createTime,
    this.taskStatus = TaskStatus.downloading,
    this.progress = -1.0,
    this.totalSize = -1,
    this.totalDone = -1,
    this.downloadRate = -1,
    this.uploadRate = -1,
    List<DownloadPartTask>? taskParts,
  }) : createTime = createTime ?? DateTime.now(),
       taskParts = taskParts ?? [];

  // ========== 计算属性 ==========

  /// 是否已完成
  bool get isCompleted => progress >= 0.0 && progress >= 1.0;

  /// 是否正在下载
  bool get isDownloading => taskStatus == TaskStatus.downloading;

  /// 是否暂停
  bool get isPaused => taskStatus == TaskStatus.paused;

  /// 是否在队列中等待
  bool get isQueued => taskStatus == TaskStatus.queued;

  /// 是否正在解析
  bool get isParsing => taskStatus == TaskStatus.parsing;

  /// 获取进度百分比字符串；未知时返回空字符串
  String get progressPercent {
    if (progress < 0) return '';
    final rawProgress = progress > 1.0 ? progress / 100.0 : progress;
    return '${(rawProgress * 100).toStringAsFixed(1)}%';
  }

  // ========== 持久化 ==========

  /// 保存任务状态（轻量，仅 taskStatus）
  Future<void> saveTaskStatus() async {
    if (id == null) return;
    await DatabaseManager.updateTaskControlStatus(id!, taskStatus: taskStatus);
  }

  /// 保存任务状态和进度（taskStatus + progress）
  Future<void> save() async {
    if (id == null) return;
    await DatabaseManager.updateTaskStatusAndProgress(
      id!,
      taskStatus: taskStatus,
      progress: progress,
      totalSize: totalSize,
      totalDone: totalDone,
    );
  }

  Future<void> saveFilename() async {
    if (id == null || filename == null) return;
    await DatabaseManager.updateTaskFilename(id!, filename!);
  }

  /// 保存任务全量字段（insert or replace）
  Future<void> saveFull() async {
    await DatabaseManager.insertOrUpdateTask(this);
  }

  /// 转换为数据库存储格式（子类重写添加协议特有字段）
  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'name': name,
    'savePath': savePath,
    'filename': filename,
    'infoHash': infoHash,
    'addedTime': createTime.toIso8601String(),
    'taskType': taskType,
    'taskStatus': taskStatus.value,
    'lastProgress': progress,
    'lastTotalSize': totalSize,
    'lastTotalDone': totalDone,
  };

  /// 从数据库 Map 创建对应类型的任务实例
  static DownloadTask fromMap(Map<String, dynamic> map) {
    final taskType = map['taskType'] as int? ?? DownloadTaskType.magnet;
    if (taskType == DownloadTaskType.http) {
      return HttpDownloadTask.fromMap(map);
    } else if (DownloadTaskType.isTorrentBased(taskType)) {
      return MagnetDownloadTask.fromMap(map);
    }
    // fallback
    return DownloadTask(
      id: map['id'] as int?,
      name: map['name'] ?? '',
      taskType: taskType,
      infoHash: map['infoHash'],
      savePath: map['savePath'] ?? '',
      filename: map['filename'],
      createTime: DateTime.parse(map['addedTime']),
      taskStatus: TaskStatus.fromValue(
        map['taskStatus'] ?? TaskStatus.downloading.value,
      ),
      progress: map['lastProgress'] ?? -1.0,
      totalSize: map['lastTotalSize'] ?? -1,
      totalDone: map['lastTotalDone'] ?? -1,
    );
  }
}
