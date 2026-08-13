import '../../download_task.dart';
import '../../task_status.dart';

/// Magnet / Torrent 任务的来源类型
///
/// | 值 | 枚举  | 说明            |
/// |----|------|-----------------|
/// | 0  | link | 磁力链接         |
/// | 1  | file | 本地 .torrent 文件 |
enum MagnetSourceType {
  /// 磁力链接（`magnet:?xt=urn:btih:...`）
  link(0, '磁力链接'),

  /// 本地 `.torrent` 文件路径
  file(1, '.torrent 文件');

  final int value;
  final String description;
  const MagnetSourceType(this.value, this.description);

  static MagnetSourceType fromValue(int v) {
    for (final t in MagnetSourceType.values) {
      if (t.value == v) return t;
    }
    return MagnetSourceType.link;
  }
}

/// Magnet / Torrent 文件下载任务
///
/// 同时支持磁力链接和 .torrent 文件两种来源，通过 [sourceType] 区分。
/// - [MagnetSourceType.link]：[magnetUri] 有值，[torrentPath] 为 null
/// - [MagnetSourceType.file]：[torrentPath] 有值，[magnetUri] 可为 null（任务初始时）
class MagnetDownloadTask extends DownloadTask {
  /// 来源类型：磁力链接 or .torrent 文件
  final MagnetSourceType sourceType;

  /// 磁力链接（sourceType == link 时有值）
  final String? magnetUri;

  /// .torrent 文件本地路径（sourceType == file 时有值）
  final String? torrentPath;

  MagnetDownloadTask({
    super.key,
    required super.name,
    required super.savePath,
    required this.sourceType,
    this.magnetUri,
    this.torrentPath,
    super.filename,
    super.infoHash,
    super.createTime,
    super.taskStatus,
    super.progress,
    super.totalSize,
    super.totalDone,
    super.downloadRate,
    super.uploadRate,
    super.source,
    super.contentRoot,
  }) : super(taskType: DownloadTaskType.magnet);

  /// 是否为磁力链接来源
  bool get isMagnetLink => sourceType == MagnetSourceType.link;

  /// 是否为 .torrent 文件来源
  bool get isTorrentFile => sourceType == MagnetSourceType.file;

  @override
  Map<String, dynamic> toMap() => {
    ...super.toMap(),
    'sourceType': sourceType.value,
    'magnetUri': magnetUri,
    'torrentPath': torrentPath,
    'isMagnet': isMagnetLink ? 1 : 0,
  };

  factory MagnetDownloadTask.fromMap(Map<String, dynamic> map) {
    final status = TaskStatus.fromValue(
      map['taskStatus'] ?? TaskStatus.downloading.value,
    );
    final sourceType = MagnetSourceType.fromValue(
      map['sourceType'] as int? ?? 0,
    );
    return MagnetDownloadTask(
      key: map['key'] != null
          ? TaskKey(
              keyType: map['keyType'] as int? ?? kKeyTypeBt,
              naturalKey: map['key'] as String,
            )
          : null,
      name: map['name'] ?? '',
      savePath: map['savePath'] ?? '',
      sourceType: sourceType,
      magnetUri: map['magnetUri'] as String?,
      torrentPath: map['torrentPath'] as String?,
      filename: map['filename'],
      contentRoot: map['contentRoot'] ?? '',
      infoHash: map['infoHash'],
      createTime: DateTime.parse(map['addedTime']),
      taskStatus: status,
      progress: map['lastProgress'] ?? -1.0,
      totalSize: map['lastTotalSize'] ?? -1,
      totalDone: map['lastTotalDone'] ?? -1,
    );
  }
}
