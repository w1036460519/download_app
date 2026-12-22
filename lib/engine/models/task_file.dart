import 'task_snapshot.dart';

/// 文件进度条使用的区间状态。
enum FileSegmentStatus { pending, downloaded }

/// 与 Rust 一致，文件内的字节区间为 [start, end)。
class FileSegment {
  const FileSegment({required this.start, required this.end, required this.status});

  /// 区间起始字节偏移，从 0 开始。
  final int start;

  /// 结束偏移，不计入本区间。
  final int end;

  final FileSegmentStatus status;

  @override
  bool operator ==(Object other) =>
      other is FileSegment && start == other.start && end == other.end && status == other.status;

  @override
  int get hashCode => Object.hash(start, end, status);
}

/// 目录浏览、任务详情和种子预览共用的文件信息。
class TaskFile {
  const TaskFile({
    required this.fileIndex,
    required this.name,
    required this.path,
    required this.totalSize,
    this.fullPath = '',
    this.resolvedParent,
    this.modifiedAtMs,
    this.createdAtMs,
    this.playbackPositionMs = 0,
    this.playbackDurationMs = 0,
    this.totalDone,
    this.taskId,
    this.taskKey,
    this.isDirectory = false,
    this.selected,
    this.segments = const [],
  });

  /// 选择下载时要提交种子里的原始索引。普通目录项没有索引，记作 -1。
  final int fileIndex;

  final String name;

  /// 相对于任务保存目录的路径。未关联任务的目录项只有文件名。
  final String path;

  /// 下载设备上的实际路径。预览种子时还没分配保存位置，留空。
  final String fullPath;

  /// 目录浏览时记录的真实父目录。确认删除时防止入口链接发生改指。
  final String? resolvedParent;

  /// 文件系统时间（Unix 毫秒），目录接口未提供时为 null。
  final int? modifiedAtMs;
  final int? createdAtMs;

  /// 最近一次播放位置与媒体时长，单位为毫秒。
  final int playbackPositionMs;
  final int playbackDurationMs;

  /// 文件总大小，单位为字节。
  final int totalSize;

  /// 已下载的字节数，解析种子文件时可能未提供。
  final int? totalDone;
  final String? taskId;
  final TaskKey? taskKey;
  final bool isDirectory;

  /// 是否选中该文件。普通目录项没有选择状态。
  final bool? selected;

  /// 文件的下载区间列表，未提供区间时为空。
  final List<FileSegment> segments;
}
