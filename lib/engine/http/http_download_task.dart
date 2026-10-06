import '../../download_task.dart';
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

  /// 剩余字节数；-1 表示未知
  int remaining;

  /// 预计剩余时间（秒）；-1 表示未知
  double eta;

  /// 引擎返回消息（错误描述等）
  String message;

  HttpDownloadTask({
    super.key,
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
    super.source,
    super.contentRoot,
    required this.url,
    this.supportRange = 0,
    this.etag,
    this.lastModified,
    this.remaining = -1,
    this.eta = -1,
    this.message = '',
  }) : super(taskType: DownloadTaskType.http);

  @override
  Map<String, dynamic> toMap() => {
    ...super.toMap(),
    'url': url,
    'outputPath': savePath,
    'supportRange': supportRange,
    'etag': etag,
    'lastModified': lastModified,
  };

  factory HttpDownloadTask.fromMap(Map<String, dynamic> map) {
    final status = TaskStatus.fromValue(
      map['taskStatus'] ?? TaskStatus.downloading.value,
    );
    return HttpDownloadTask(
      key: map['key'] != null
          ? TaskKey(
              keyType: map['keyType'] as int? ?? kKeyTypeHttp,
              naturalKey: map['key'] as String,
            )
          : null,
      name: map['name'] ?? '',
      url: map['url'] ?? map['infoHash'] ?? '',
      savePath: map['savePath'] ?? map['outputPath'] ?? '',
      filename: map['filename'],
      contentRoot: map['contentRoot'] ?? '',
      infoHash: map['infoHash'] ?? map['url'],
      createTime: DateTime.parse(map['addedTime']),
      taskStatus: status,
      progress: map['lastProgress'] ?? -1.0,
      totalSize: map['lastTotalSize'] ?? -1,
      totalDone: map['lastTotalDone'] ?? -1,
      supportRange: map['supportRange'] ?? 0,
      etag: map['etag'],
      lastModified: map['lastModified'],
    );
  }

  /// 从 FileRecord JSON 值对象构造（进度回调 payload，HTTP 协议分发）
  ///
  /// HTTP 协议下识别键为下载 URL，同时作为 infoHash 与 url 字段来源。
  /// 字段语义参照 wrapper src/core/file_record.h 的 FileRecord。
  factory HttpDownloadTask.fromRecord(DwFileRecordData r) {
    return HttpDownloadTask(
      key: r.key,
      name: r.rootName,
      savePath: r.savePath,
      contentRoot: r.rootName,
      url: r.url,
      filename: r.rootName.isNotEmpty ? r.rootName : null,
      infoHash: r.url.isNotEmpty ? r.url : null,
      taskStatus: r.status,
      progress: r.progress,
      totalSize: r.totalSize,
      totalDone: r.totalDone,
      downloadRate: r.downloadRate,
      message: r.message,
      source: r.type,
    );
  }

  @override
  String toString() =>
      'HttpDownloadTask(url: $url, taskStatus: $taskStatus, '
      'progress: $progress, downloadRate: $downloadRate)';
}
