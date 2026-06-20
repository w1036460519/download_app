import 'dart:ffi';

import 'package:ffi/ffi.dart';

import '../../database_manager.dart';
import '../../download_task.dart';
import '../../task_part.dart';
import '../../task_status.dart';
import 'download_wrapper_binding.dart';

/// HTTP 下载任务
///
/// 继承 [DownloadTask]，扩展 HTTP 特有字段。
/// 同时作为 FFI 进度回调的数据载体（替代原 `HttpTask` DTO）。
class HttpDownloadTask extends DownloadTask {
  /// 下载 URL（与 infoHash 同值）
  final String url;

  /// 是否支持 Range 分片：0=不支持, 1=支持
  int supportRange;

  /// HTTP ETag（续传校验）
  String? etag;

  /// HTTP Last-Modified
  String? lastModified;

  /// 探测状态：1=需探测, 0=已探测完成
  int probing;

  /// 剩余字节数；-1 表示未知
  int remaining;

  /// 预计剩余时间（秒）；-1 表示未知
  double eta;

  /// 引擎返回消息（错误描述等）
  String message;

  /// 追踪 ID（引擎内部标识）
  String traceId;

  HttpDownloadTask({
    super.id,
    required super.name,
    required super.savePath,
    super.filename,
    super.infoHash,
    super.createTime,
    super.taskStatus,
    super.progress,
    super.totalSize,
    super.totalDone,
    super.downloadRate,
    super.uploadRate,
    super.taskParts,
    required this.url,
    this.supportRange = 0,
    this.etag,
    this.lastModified,
    this.probing = 0,
    this.remaining = -1,
    this.eta = -1,
    this.message = '',
    this.traceId = '',
  }) : super(taskType: DownloadTaskType.http);

  @override
  Map<String, dynamic> toMap() => {
    ...super.toMap(),
    'url': url,
    'outputPath': savePath,
    'supportRange': supportRange,
    'etag': etag,
    'lastModified': lastModified,
    'probing': probing,
  };

  factory HttpDownloadTask.fromMap(Map<String, dynamic> map) {
    final status = TaskStatus.fromValue(
      map['taskStatus'] ?? TaskStatus.downloading.value,
    );
    return HttpDownloadTask(
      id: map['id'] as int?,
      name: map['name'] ?? '',
      url: map['url'] ?? map['infoHash'] ?? '',
      savePath: map['savePath'] ?? map['outputPath'] ?? '',
      filename: map['filename'],
      infoHash: map['infoHash'] ?? map['url'],
      createTime: DateTime.parse(map['addedTime']),
      taskStatus: status,
      progress: map['lastProgress'] ?? -1.0,
      totalSize: map['lastTotalSize'] ?? -1,
      totalDone: map['lastTotalDone'] ?? -1,
      supportRange: map['supportRange'] ?? 0,
      etag: map['etag'],
      lastModified: map['lastModified'],
      probing: map['probing'] ?? 0,
    );
  }

  /// 从 C 端 `tw_progress_t` 结构体构造（替代原 `HttpTask.fromStruct`）
  factory HttpDownloadTask.fromStruct(TwProgress p) {
    // 提取分片状态（taskId 在 handler 层通过 URL 查找后赋值，此处默认为 0）
    final parts = <HttpDownloadPartTask>[];
    if (p.partStates.address != 0 && p.partCount > 0) {
      for (int i = 0; i < p.partCount; i++) {
        parts.add(HttpDownloadPartTask.fromStruct(p.partStates[i]));
      }
    }

    return HttpDownloadTask(
      name: p.filename.address != 0 ? p.filename.toDartString() : '',
      savePath: p.outputPath.address != 0 ? p.outputPath.toDartString() : '',
      url: p.url.address != 0 ? p.url.toDartString() : '',
      filename: p.filename.address != 0 ? p.filename.toDartString() : null,
      infoHash: p.url.address != 0 ? p.url.toDartString() : null,
      taskStatus: TaskStatus.fromValue(p.taskStatus),
      progress: p.progress,
      totalSize: p.totalSize,
      totalDone: p.totalDone,
      downloadRate: p.downloadRate >= 0 ? p.downloadRate.toInt() : -1,
      remaining: p.remaining,
      eta: p.eta,
      supportRange: p.supportRange,
      etag: p.etag.address != 0 ? p.etag.toDartString() : '',
      lastModified: p.lastModified.address != 0
          ? p.lastModified.toDartString()
          : '',
      probing: p.probing,
      message: p.message.address != 0 ? p.message.toDartString() : '',
      traceId: p.traceId.address != 0 ? p.traceId.toDartString() : '',
      taskParts: parts,
    );
  }

  @override
  String toString() =>
      'HttpDownloadTask(url: $url, taskStatus: $taskStatus, '
      'progress: $progress, downloadRate: $downloadRate, '
      'parts: ${taskParts.length})';
}

/// HTTP 分片任务
///
/// 继承 [DownloadPartTask]，扩展 HTTP 分片特有字段。
/// start / end / done 已在基类中定义。
class HttpDownloadPartTask extends DownloadPartTask {
  /// 分片实时速率（B/s）
  final double speed;

  /// 分片状态（对应 [DwTaskStatus] 值）
  final int status;

  /// 失败原因（对应 [DwReason] 值）
  final int reason;

  HttpDownloadPartTask({
    super.id,
    required super.taskId,
    required super.index,
    super.progress,
    super.start,
    super.end,
    super.done,
    this.speed = 0.0,
    this.status = 0,
    this.reason = 0,
  });

  /// 从 C 端结构体深拷贝
  factory HttpDownloadPartTask.fromStruct(TwPartState p, {int taskId = 0}) {
    return HttpDownloadPartTask(
      taskId: taskId,
      index: p.index,
      progress: p.progress,
      start: p.start,
      end: p.end,
      done: p.done,
      speed: p.speed,
      status: p.status,
      reason: p.reason,
    );
  }

  @override
  Map<String, dynamic> toMap() => {
    ...super.toMap(),
    'speed': speed,
    'status': status,
    'reason': reason,
  };

  factory HttpDownloadPartTask.fromMap(Map<String, dynamic> map) {
    return HttpDownloadPartTask(
      id: map['id'] as int?,
      taskId: map['taskId'] as int,
      index: map['partIndex'] as int,
      progress: map['progress'] as double? ?? -1.0,
      start: map['start'] as int? ?? -1,
      end: map['end'] as int? ?? -1,
      done: map['done'] as int? ?? -1,
      speed: map['speed'] as double? ?? 0.0,
      status: map['status'] as int? ?? 0,
      reason: map['reason'] as int? ?? 0,
    );
  }

  @override
  String toString() =>
      'HttpDownloadPartTask(#$index: ${(progress * 100).toStringAsFixed(1)}%, '
      'done=$done/$size, speed=${speed.toStringAsFixed(0)} B/s)';
}
