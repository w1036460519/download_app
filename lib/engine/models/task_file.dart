/// Wrapper FileSegment 状态。
enum FileSegmentStatus {
  /// 0，尚未下载。
  notDownloaded,

  /// 1，已下载。
  downloaded,

  /// 2，下载失败。
  failed,
}

/// 文件内的字节区间，包含结束字节。
class FileSegment {
  const FileSegment({required this.start, required this.end, required this.status});

  /// 区间起始字节偏移，从 0 开始。
  final int start;

  /// 区间结束字节偏移，包含该字节。
  final int end;

  /// 区间下载状态，对应 wrapper 的 status。
  final FileSegmentStatus status;

  @override
  bool operator ==(Object other) =>
      other is FileSegment && start == other.start && end == other.end && status == other.status;

  @override
  int get hashCode => Object.hash(start, end, status);

  factory FileSegment.fromJson(Map<String, dynamic> json) => FileSegment(
    start: (json['start'] as num).toInt(),
    end: (json['end'] as num).toInt(),
    status: FileSegmentStatus.values[(json['status'] as num).toInt()],
  );
}

/// Wrapper TaskFile 在 App 侧使用的字段。
class TaskFile {
  const TaskFile({
    required this.fileIndex,
    required this.name,
    required this.path,
    required this.totalSize,
    this.fullPath = '',
    this.modifiedAtMs,
    this.createdAtMs,
    this.playbackPositionMs = 0,
    this.playbackDurationMs = 0,
    this.totalDone,
    this.taskId,
    this.isDirectory = false,
    this.prioritize,
    this.segments = const [],
  });

  /// 文件在任务中的索引，提交指定文件下载时使用，缺失时为 -1。
  final int fileIndex;

  /// 文件名，对应 wrapper 的 name。
  final String name;

  /// 任务内的相对路径，对应 wrapper 的 path。
  final String path;
  final String fullPath;

  /// 文件系统时间，Unix 毫秒。旧版 wrapper 或缺失的时间返回 null。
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
  final bool isDirectory;

  /// 下载优先级，0 表示跳过，null 表示未知。
  final int? prioritize;

  /// 文件的下载区间列表，未提供区间时为空。
  final List<FileSegment> segments;

  factory TaskFile.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String? ?? '';
    return TaskFile(
      fileIndex: (json['file_index'] as num?)?.toInt() ?? -1,
      name: name,
      taskId: switch (json['task_id']) {
        final String id when id.isNotEmpty => id,
        _ => null,
      },
      isDirectory: json['is_dir'] as bool? ?? false,
      path: json['path'] as String? ?? name,
      fullPath: json['full_path'] as String? ?? '',
      modifiedAtMs: (json['modified_at_ms'] as num?)?.toInt(),
      createdAtMs: (json['created_at_ms'] as num?)?.toInt(),
      playbackPositionMs: (json['playback_position_ms'] as num?)?.toInt() ?? 0,
      playbackDurationMs: (json['playback_duration_ms'] as num?)?.toInt() ?? 0,
      totalSize: (json['total_size'] as num?)?.toInt() ?? 0,
      totalDone: (json['total_done'] as num?)?.toInt(),
      prioritize: (json['prioritize'] as num?)?.toInt(),
      segments: (json['segments'] as List? ?? const [])
          .map((segment) => FileSegment.fromJson(segment as Map<String, dynamic>))
          .toList(growable: false),
    );
  }
}
