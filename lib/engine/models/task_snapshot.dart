import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../task_status.dart';

// 客户端列表的协议分类。本地文件不提交内核。
const int kKeyTypeHttp = 0;
const int kKeyTypeBt = 1;
const int kKeyTypeLocal = 2;
const int kKeyTypeEd2k = 3;

/// 命令使用 kernelId 定位实例，保留来源用于展示和复制。
class TaskKey {
  /// 任务所属的客户端。
  final String clientId;

  /// HTTP、BT、本地文件、ED2K 分别用 0、1、2、3 表示。
  final int keyType;

  /// 本地来源标识。含有签名或链接时禁止写入日志。
  final String naturalKey;

  /// Rust 的命名空间与任务序号。相同地址删除后重建会分配新序号。
  final (int, int)? kernelId;
  const TaskKey({required this.clientId, required this.keyType, required this.naturalKey, this.kernelId});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TaskKey &&
          other.clientId == clientId &&
          other.keyType == keyType &&
          other.naturalKey == naturalKey &&
          other.kernelId == kernelId);

  @override
  int get hashCode => Object.hash(clientId, keyType, naturalKey, kernelId);

  /// 日志只记录短摘要。
  /// 同一来源在不同设备上会得到相同值，任务匹配仍需使用完整的 TaskKey。
  String get logTag => sha256.convert(utf8.encode(naturalKey)).toString().substring(0, 16);

  @override
  String toString() => 'TaskKey(type=$keyType, ref=$logTag)';
}

/// 文件中的固定逻辑区间，结束位置不包含在内。
class HttpPart {
  const HttpPart(this.start, this.end, this.downloaded);
  final int start;
  final int end;
  final int downloaded;

  double get fraction => end <= start ? 0 : (downloaded / (end - start)).clamp(0.0, 1.0);

  // 每次读取详情都会构造新的分片对象。区间和已下载量没变，就不必重绘。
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

/// 列表与变更使用同一份摘要，详情另含速率历史及分片。
class TaskSnapshot {
  static const storageBlockedMessage = '无法访问下载文件，请检查存储设备和目录权限后点“继续”。若仍失败，请重启应用。';

  /// 由客户端、协议和任务标识组成的复合键。
  final TaskKey key;

  /// 引擎最终使用的目录，可能包含为避开重名文件而新建的子目录。
  final String savePath;

  final String name;

  /// 内核返回规范化磁链，保留参数。通过种子文件添加的任务可能没有链接。
  final String magnetLink;

  /// 多文件种子即使只选一个文件，也按目录展示。
  final bool isDirectory;
  final String extension;

  final TaskStatus status;

  /// 可重试的等待与终止失败分开，便于在队列中解释当前阻塞原因。
  final String? statusHint;

  /// 任务总大小（字节），BT 只统计已选文件，未知时为 -1。
  final int totalSize;

  /// 已写入所选文件的去重字节。下载进度和写入速度沿用此口径。
  final int totalDone;
  final int? verifiedBytes;
  final int? recoverableBytes;

  /// 仅详情返回。本次运行正文实际传输量含重试和跨文件额外数据，重启清零。
  /// 按任务方向读取，与全引擎的 BT 套接字流量分开。
  final int? sessionDownload;
  final int? sessionUpload;

  Iterable<(String, int)> get transferMetrics sync* {
    if (verifiedBytes case final bytes?) yield ('已校验', bytes);
    if (recoverableBytes case final bytes?) yield ('可恢复', bytes);
    if (sessionDownload case final bytes?) yield ('本次正文 ↓', bytes);
    if (sessionUpload case final bytes?) yield ('本次正文 ↑', bytes);
  }

  /// 实时速率（字节/秒）。-1 表示未提供，0 表示当前没有流量。
  final int downloadRate;
  final int uploadRate;
  final int uploadedBytes;
  final int? connections;
  final int priority;
  final String? share;

  /// 只表示此任务的手动停止意图，与全局分享开关、暂停和倍率达标相互独立。
  final bool sharingStoppedByUser;

  /// 任务完成后是否继续通告。仅 BT 详情提供，来源尚未恢复时为 null。
  final bool? announceAfterComplete;

  /// 当前会话追加站点或修改通告策略的回执。重启仅恢复站点，不重放回执。
  final String? trackerUpdate;

  static String? trackerUpdateLabel(Object? data) => switch (data) {
    {
      'added': int added,
      'duplicated': int duplicate,
      'invalid': int invalid,
      'blocked': int blocked,
      'exceeded': int exceeded,
      'total': int total,
    } =>
      '新增 $added，重复 $duplicate，无效 $invalid，策略拒绝 $blocked，超限 $exceeded，合计 $total',
    _ => null,
  };

  String? get shareLabel => switch (share) {
    'Waiting' => '等待分享',
    'Available' => '可分享',
    'Serving' => '分享中',
    'Stopping' => '正在停止',
    'Paused' => '已暂停',
    'Stopped' => '已停止',
    'TargetReached' => '已达分享目标',
    _ => null,
  };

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

  /// 用于识别错误类别，原文可能包含路径或签名链接，不能直接记录。
  final String lastError;
  final String? failureKind;

  final int? httpStatus;

  /// 删除成功的事件标记，为 true 时从列表移除任务。
  final bool isDelete;

  /// 引擎最后修改任务的时间（Unix 毫秒），用于忽略迟到的旧摘要。
  final int modifiedAtMs;

  const TaskSnapshot({
    required this.key,
    required this.savePath,
    required this.name,
    this.magnetLink = '',
    this.isDirectory = true,
    this.extension = '',
    required this.status,
    this.statusHint,
    required this.totalSize,
    required this.totalDone,
    this.verifiedBytes,
    this.recoverableBytes,
    this.sessionDownload,
    this.sessionUpload,
    required this.downloadRate,
    required this.uploadRate,
    this.share,
    this.sharingStoppedByUser = false,
    this.announceAfterComplete,
    this.trackerUpdate,
    this.uploadedBytes = 0,
    this.connections,
    this.priority = 0,
    this.maxDownloadRate = -1,
    this.maxUploadRate = -1,
    this.completedAtMs = 0,
    this.downloadRateHistory = const [],
    this.uploadRateHistory = const [],
    this.httpParts = const [],
    required this.createdAtMs,
    this.lastError = '',
    this.failureKind,
    this.httpStatus,
    required this.isDelete,
    this.modifiedAtMs = 0,
  });

  /// 任务内容未变化时仅更新速率，不修改已交给页面的旧快照。
  TaskSnapshot withRates(int down, int up, int maxDown, int maxUp) => TaskSnapshot(
    key: key,
    savePath: savePath,
    name: name,
    magnetLink: magnetLink,
    isDirectory: isDirectory,
    extension: extension,
    status: status,
    statusHint: statusHint,
    totalSize: totalSize,
    totalDone: totalDone,
    verifiedBytes: verifiedBytes,
    recoverableBytes: recoverableBytes,
    sessionDownload: sessionDownload,
    sessionUpload: sessionUpload,
    downloadRate: down,
    uploadRate: up,
    share: share,
    sharingStoppedByUser: sharingStoppedByUser,
    announceAfterComplete: announceAfterComplete,
    trackerUpdate: trackerUpdate,
    uploadedBytes: uploadedBytes,
    connections: connections,
    priority: priority,
    maxDownloadRate: maxDown,
    maxUploadRate: maxUp,
    completedAtMs: completedAtMs,
    downloadRateHistory: downloadRateHistory,
    uploadRateHistory: uploadRateHistory,
    httpParts: httpParts,
    createdAtMs: createdAtMs,
    lastError: lastError,
    failureKind: failureKind,
    httpStatus: httpStatus,
    isDelete: isDelete,
    modifiedAtMs: DateTime.now().millisecondsSinceEpoch,
  );

  /// 删除增量只携带任务键，不能继续展示或读取详情。
  const TaskSnapshot.deleted(TaskKey key)
    : this(
        key: key,
        savePath: '',
        name: '',
        status: TaskStatus.deleting,
        totalSize: -1,
        totalDone: 0,
        downloadRate: 0,
        uploadRate: 0,
        createdAtMs: 0,
        isDelete: true,
      );

  /// Rust 返回字节数，界面统一使用 0 到 1 的比例。
  double get progress => totalSize > 0 ? totalDone / totalSize : -1.0;
}
