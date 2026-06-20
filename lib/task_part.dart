/// 分片任务基类
///
/// 所有协议的分片模型统一继承此类，包含通用字段：
/// - [id]       ：分片自身数据库 ID（可为 null，尚未持久化时）
/// - [taskId]   ：所属任务的数据库 ID
/// - [index]    ：分片序号（0 起）
/// - [start]    ：分片在文件中的起始字节（含）
/// - [end]      ：分片在文件中的结束字节（含）
/// - [done]     ：本分片已下载字节
/// - [progress] ：分片进度 (0.0 - 1.0)；-1.0 表示未知
///
/// 具体协议通过子类扩展：
/// - [HttpDownloadPartTask] — HTTP 分片（含 size/speed/status/reason）
class DownloadPartTask {
  /// 分片自身数据库 ID（未持久化时为 null）
  final int? id;

  /// 所属任务 ID
  final int taskId;

  /// 分片序号（0 起）
  final int index;

  /// 分片在文件中的起始字节（含）；-1 表示未分配
  int start;

  /// 分片在文件中的结束字节（含）；-1 表示未分配
  int end;

  /// 本分片已下载字节；-1 表示未知
  int done;

  /// 分片进度 (0.0 - 1.0)；-1.0 表示未知
  double progress;

  DownloadPartTask({
    this.id,
    required this.taskId,
    required this.index,
    this.start = -1,
    this.end = -1,
    this.done = -1,
    this.progress = -1.0,
  });

  /// 分片总字节数（end - start + 1）；未分配时返回 -1
  int get size => (start >= 0 && end >= start) ? end - start + 1 : -1;

  /// 转换为数据库存储格式（子类重写添加协议特有字段）
  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'taskId': taskId,
    'partIndex': index,
    'start': start,
    'end': end,
    'done': done,
    'progress': progress,
  };

  /// 从数据库 Map 创建基类分片（子类应使用自己的 fromMap）
  factory DownloadPartTask.fromMap(Map<String, dynamic> map) {
    return DownloadPartTask(
      id: map['id'] as int?,
      taskId: map['taskId'] as int,
      index: map['partIndex'] as int,
      start: map['start'] as int? ?? -1,
      end: map['end'] as int? ?? -1,
      done: map['done'] as int? ?? -1,
      progress: map['progress'] as double? ?? -1.0,
    );
  }

  @override
  String toString() =>
      'DownloadPartTask(#$index: ${(progress * 100).toStringAsFixed(1)}%, '
      'done=$done/$size)';
}
