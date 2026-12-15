import '../../task_status.dart';

// HTTP 协议标识（对应 dw_protocol_t.DW_PROTOCOL_HTTP）
const int _kProtocolHttp = 0;

// BT/Torrent 协议标识（对应 dw_protocol_t.DW_PROTOCOL_TORRENT）
const int _kProtocolTorrent = 1;

// 本地文件协议标识（对应 dw_protocol_t.DW_PROTOCOL_LOCAL）
const int _kProtocolLocal = 2;

// 任务键类型别名（与 dw_protocol_t 同值域）
//   HTTP  → naturalKey = url
//   BT    → naturalKey = info_hash
//   LOCAL → naturalKey = root_name
const int kKeyTypeHttp = _kProtocolHttp;
const int kKeyTypeBt = _kProtocolTorrent;
const int kKeyTypeLocal = _kProtocolLocal;

/// 任务唯一键（Dart 侧值对象）
///
/// 三元组 `(clientId, keyType, naturalKey)` 与 wrapper 侧 union_id 对齐：
///   - clientId    ：客户端标识（UUID v4）
///   - keyType     ：协议枚举（dw_protocol_t）
///   - naturalKey  ：HTTP=url / BT=info_hash / LOCAL=root_name
class TaskKey {
  /// 所属客户端标识，对应 client_id。
  final String clientId;

  /// 任务协议编码，0 为 HTTP，1 为 BT，2 为本地文件。
  final int keyType;

  /// 任务标识，对应 task_id。HTTP 使用 URL，BT 使用 info hash。
  final String naturalKey;

  const TaskKey({required this.clientId, required this.keyType, required this.naturalKey});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TaskKey && other.clientId == clientId && other.keyType == keyType && other.naturalKey == naturalKey);

  @override
  int get hashCode => Object.hash(clientId, keyType, naturalKey);

  @override
  String toString() => 'TaskKey($clientId, $keyType, $naturalKey)';
}

/// 文件中的固定逻辑区间，结束位置不包含在内。
class HttpPart {
  const HttpPart(this.start, this.end, this.downloaded);
  final int start;
  final int end;
  final int downloaded;

  double get fraction => end <= start ? 0 : (downloaded / (end - start)).clamp(0.0, 1.0);

  // 每次回调都会重新解析分片，按区间与已下载量判断是否需要刷新。
  @override
  bool operator ==(Object other) =>
      other is HttpPart && start == other.start && end == other.end && downloaded == other.downloaded;

  @override
  int get hashCode => Object.hash(start, end, downloaded);

  static List<HttpPart> read(Object? data) => [
    if (data is List)
      for (final part in data)
        if (part case {'start': int start, 'end': int end, 'downloaded': int done})
          if (end > start && start >= 0) HttpPart(start, end, done.clamp(0, end - start)),
  ];
}

/// Wrapper 的任务列表元素和进度回调使用相同的 JSON 结构。
class TaskSnapshot {
  /// 由客户端、协议和任务标识组成的复合键。
  final TaskKey key;

  /// 任务保存目录，对应 save_path。
  final String savePath;

  /// 任务名称，对应 name。
  final String name;

  /// BT 任务的磁力链接，对应 magnet_link。
  final String magnetLink;

  /// 对应 Wrapper 的 file_type 和 ext。
  final bool isDirectory;
  final String extension;

  /// 任务状态，由 wrapper 的 status 解码得到。
  final TaskStatus status;

  /// 任务总大小，单位为字节，未知时为 -1。
  final int totalSize;

  /// 任务已下载的字节数。
  final int totalDone;

  /// 实时下载速率，单位为字节每秒，缺失时为 -1。
  final int downloadRate;

  /// 实时上传速率，单位为字节每秒，缺失时为 -1。
  final int uploadRate;

  /// 下载阶段记录到的峰值速率，单位为字节每秒。
  final int maxDownloadRate;
  final int maxUploadRate;

  /// 完成事件时间，单位为 Unix 毫秒，未记录时为 0。
  final int completedAtMs;

  /// 已保存的下载和上传速率样本，单位为字节每秒。
  final List<double> downloadRateHistory;
  final List<double> uploadRateHistory;
  final List<HttpPart> httpParts;

  /// 任务创建时间，单位为 Unix 毫秒。
  final int createdAtMs;

  /// 引擎诊断信息，仅供日志使用。
  final String lastError;

  /// 软删除标记，进度回调中为 true 时移除任务。
  final bool isDelete;

  /// 任务最近一次同步的时间，单位为 Unix 毫秒。
  final int modifiedAtMs;

  const TaskSnapshot({
    required this.key,
    required this.savePath,
    required this.name,
    this.magnetLink = '',
    this.isDirectory = true,
    this.extension = '',
    required this.status,
    required this.totalSize,
    required this.totalDone,
    required this.downloadRate,
    required this.uploadRate,
    this.maxDownloadRate = -1,
    this.maxUploadRate = -1,
    this.completedAtMs = 0,
    this.downloadRateHistory = const [],
    this.uploadRateHistory = const [],
    this.httpParts = const [],
    required this.createdAtMs,
    this.lastError = '',
    required this.isDelete,
    this.modifiedAtMs = 0,
  });

  factory TaskSnapshot.fromJson(Map<String, dynamic> json) {
    List<double> readRateHistory(String key) => (json[key] as List? ?? const [])
        .map((sample) => sample is num && sample.isFinite && sample >= 0 ? sample.toDouble() : -1.0)
        .toList(growable: false);

    return TaskSnapshot(
      key: TaskKey(
        clientId: json['client_id'] as String? ?? '',
        keyType: (json['task_protocol'] as num?)?.toInt() ?? kKeyTypeLocal,
        naturalKey: json['task_id'] as String? ?? '',
      ),
      savePath: json['save_path'] as String? ?? '',
      name: json['name'] as String? ?? '',
      magnetLink: json['magnet_link'] as String? ?? '',
      isDirectory: json['file_type'] as bool? ?? true,
      extension: json['ext'] as String? ?? '',
      status: TaskStatus.fromValue((json['status'] as num?)?.toInt() ?? 0),
      totalSize: (json['total_size'] as num?)?.toInt() ?? -1,
      totalDone: (json['total_done'] as num?)?.toInt() ?? 0,
      downloadRate: (json['download_rate'] as num?)?.toInt() ?? -1,
      uploadRate: (json['upload_rate'] as num?)?.toInt() ?? -1,
      maxDownloadRate: (json['max_download_rate'] as num?)?.toInt() ?? -1,
      maxUploadRate: (json['max_upload_rate'] as num?)?.toInt() ?? -1,
      completedAtMs: (json['completed_at'] as num?)?.toInt() ?? 0,
      downloadRateHistory: readRateHistory('download_rate_history'),
      httpParts: HttpPart.read(json['http_parts']),
      uploadRateHistory: readRateHistory('upload_rate_history'),
      lastError: json['last_error'] as String? ?? '',
      createdAtMs: (json['created_at'] as num?)?.toInt() ?? 0,
      modifiedAtMs: (json['modified_at'] as num?)?.toInt() ?? 0,
      isDelete: json['is_delete'] as bool? ?? false,
    );
  }

  double get progress => totalSize > 0 ? totalDone / totalSize : -1.0;
}
