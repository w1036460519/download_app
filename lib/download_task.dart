import 'dart:io';

import 'engine/http/download_wrapper_binding.dart';
import 'engine/http/http_download_task.dart';
import 'engine/magnet/magnet_download_task.dart';
import 'settings_manager.dart';
import 'task_status.dart';

export 'engine/http/download_wrapper_binding.dart'
    show TaskKey, kKeyTypeHttp, kKeyTypeBt, kKeyTypeLocal;
export 'engine/http/http_download_task.dart';
export 'engine/magnet/magnet_download_task.dart';

/// 下载任务基类（用于列表展示）
///
/// 包含通用展示字段、文件路径、任务标识和分片进度。
/// 具体协议类型通过继承扩展：
/// - [HttpDownloadTask] — HTTP 下载特有字段
/// - [MagnetDownloadTask] — Magnet / Torrent 下载特有字段
class DownloadTask {
  // ========== 标识字段 ==========

  /// 任务唯一键（keyType + naturalKey）
  ///
  /// C 端无对应结构体，接口层拆为 (protocol, natural_key) 平铺传参：
  ///   - HTTP  任务：naturalKey = url
  ///   - BT    任务：naturalKey = info_hash
  ///   - LOCAL 条目：naturalKey = content_root
  final TaskKey? key;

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

  /// 原始根名（PARSED 事件中的 original_root_name，即种子原始目录名）
  /// 空串 = 尚未解析（PARSED 前）。
  String originalRootName;

  /// save_path 下的实际根目录名（物理路径 = savePath/contentRoot）
  /// 空串 = 尚未定名（PARSED 前）。
  String contentRoot;

  /// 创建时间
  final DateTime createTime;

  /// 来源（dw_source_t）：0=本地文件条目 1=HTTP 任务 2=BT 任务
  final int source;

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

  // ========== 构造 ==========

  DownloadTask({
    this.key,
    required this.name,
    required this.taskType,
    this.infoHash,
    required this.savePath,
    this.filename,
    this.originalRootName = '',
    this.contentRoot = '',
    DateTime? createTime,
    this.taskStatus = TaskStatus.downloading,
    this.progress = -1.0,
    this.totalSize = -1,
    this.totalDone = -1,
    this.downloadRate = -1,
    this.uploadRate = -1,
    this.source = 0,
  }) : createTime = createTime ?? DateTime.now();

  /// 兼容旧 API：等同于 `key?.naturalKey`。
  ///
  /// UI 层（选择状态、播放器导航）以 naturalKey 作为字符串标识使用。
  /// 注意：naturalKey 在 keyType 间不冲突（url / info_hash / content_root
  /// 三类取值域互不相交），所以用 naturalKey 字符串作主键不会跨类型冲突。
  String? get taskId => key?.naturalKey;

  /// OpenID：本机自然键（HTTP=url / BT=info_hash / LOCAL=content_root）。
  ///
  /// 本机范围内唯一，等同于 [taskId]。语义命名以便与 [unionId] 配套使用。
  String? get openId => key?.naturalKey;

  /// UnionID：跨客户端全局唯一标识，格式 `clientId|keyType|naturalKey`。
  ///
  /// - `clientId` 取自 [SettingsManager.clientId]（本机 session 注入的 UUIDv4）。
  /// - `keyType` 以字符串形式出现：`HTTP` / `BT` / `LOCAL`。
  /// - 分隔符 `|` 与 url / info_hash / content_root 取值域不相交，可无歧义 split。
  String? get unionId {
    final k = key;
    if (k == null) return null;
    final clientId = SettingsManager.instance.clientId;
    final typeStr = switch (k.keyType) {
      kKeyTypeHttp => 'HTTP',
      kKeyTypeBt => 'BT',
      kKeyTypeLocal => 'LOCAL',
      _ => 'UNKNOWN',
    };
    return '$clientId|$typeStr|${k.naturalKey}';
  }

  // ========== 计算属性 ==========

  /// 是否已完成
  bool get isCompleted => progress >= 0.0 && progress >= 1.0;

  /// 是否正在下载
  bool get isDownloading => taskStatus == TaskStatus.downloading;

  /// 是否暂停
  bool get isPaused => taskStatus == TaskStatus.paused;

  /// 是否在队列中等待
  bool get isQueued => taskStatus == TaskStatus.queued;

  /// 展示名：originalRootName（种子原始名）→ contentRoot（重命名后）→ name（兜底 info_hash）。
  String get displayName {
    if (originalRootName.isNotEmpty) return originalRootName;
    if (contentRoot.isNotEmpty) return contentRoot;
    return name;
  }

  /// 获取进度百分比字符串；未知时返回空字符串
  String get progressPercent {
    if (progress < 0) return '';
    final rawProgress = progress > 1.0 ? progress / 100.0 : progress;
    return '${(rawProgress * 100).toStringAsFixed(1)}%';
  }

  /// 有效落盘目录：savePath / contentRoot（contentRoot 为空时回退到 name 兼容旧数据）。
  /// 所有物理路径拼接（播放代理、文件状态判定等）统一经此获取。
  String get effectiveDir =>
      '$savePath${Platform.pathSeparator}${contentRoot.isNotEmpty ? contentRoot : name}';

  /// 转换为数据库存储格式（子类重写添加协议特有字段）
  Map<String, dynamic> toMap() => {
    if (key != null) 'keyType': key!.keyType,
    if (key != null) 'key': key!.naturalKey,
    'name': name,
    'savePath': savePath,
    'filename': filename,
    'contentRoot': contentRoot,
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
    final key = map['key'] != null
        ? TaskKey(
            keyType: map['keyType'] as int? ?? kKeyTypeLocal,
            naturalKey: map['key'] as String,
          )
        : null;
    return DownloadTask(
      key: key,
      name: map['name'] ?? '',
      taskType: taskType,
      infoHash: map['infoHash'],
      savePath: map['savePath'] ?? '',
      filename: map['filename'],
      contentRoot: map['contentRoot'] ?? '',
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
