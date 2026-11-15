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
    this.segments = const [],
  });

  /// 文件在任务中的索引，提交指定文件下载时使用，缺失时为 -1。
  final int fileIndex;
  /// 文件名，对应 wrapper 的 name。
  final String name;
  /// 任务内的相对路径，对应 wrapper 的 path。
  final String path;
  /// 文件总大小，单位为字节。
  final int totalSize;
  /// 文件的下载区间列表，未提供区间时为空。
  final List<FileSegment> segments;

  factory TaskFile.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String? ?? '';
    return TaskFile(
      fileIndex: (json['file_index'] as num?)?.toInt() ?? -1,
      name: name,
      path: json['path'] as String? ?? name,
      totalSize: (json['total_size'] as num?)?.toInt() ?? 0,
      segments: (json['segments'] as List? ?? const [])
          .map((segment) => FileSegment.fromJson(segment as Map<String, dynamic>))
          .toList(growable: false),
    );
  }
}
