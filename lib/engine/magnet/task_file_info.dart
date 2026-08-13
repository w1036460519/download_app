import 'dart:io';

import 'package:download_app/download_task.dart';
import 'package:download_app/task_status.dart';

import '../http/download_wrapper_binding.dart';

/// 文件下载状态枚举
enum FileStatus {
  /// 已下载且物理文件存在
  downloaded,

  /// 已下载但物理文件不存在（失效）
  invalid,

  /// torrent 中包含但从未下载
  notDownloaded,
}

extension FileStatusX on FileStatus {
  String get label => switch (this) {
    FileStatus.downloaded => '已下载',
    FileStatus.invalid => '失效',
    FileStatus.notDownloaded => '未下载',
  };
}

/// 任务文件信息（含物理状态）
///
/// 在 [DwFileInfoData] 基础上附加物理磁盘状态判定，
/// 用于任务详情页展示。
class TaskFileInfo {
  /// 文件在 torrent 中的索引
  final int index;

  /// 文件相对路径（torrent 内部路径）
  final String name;

  /// 文件大小（字节）
  final int size;

  /// 文件在 torrent 全局字节流中的起始偏移（HTTP 单文件恒为 0）
  final int offset;

  /// 已下载字节数（从 piece bitmap 推算，BT 任务运行时有效）
  final int downloadedBytes;

  /// 物理磁盘状态
  FileStatus status;

  TaskFileInfo({
    required this.index,
    required this.name,
    required this.size,
    required this.status,
    this.offset = 0,
    this.downloadedBytes = 0,
  });

  /// 从 FFI 数据构造并判定物理状态
  ///
  /// [task] 所属任务，用于构造物理路径与判断完成态。
  /// [file] FFI 返回的文件信息。
  factory TaskFileInfo.fromDwFile(DownloadTask task, DwFileInfoData file) {
    final status = _resolveStatus(task, file.relPath);
    return TaskFileInfo(
      index: file.index,
      name: file.relPath,
      size: file.size,
      status: status,
      offset: file.offset,
      downloadedBytes: file.downloadedBytes,
    );
  }

  /// 下载进度百分比（0.0 ~ 1.0），size <= 0 时返回 0.0
  double get progress => size > 0 ? downloadedBytes / size : 0.0;

  /// 状态判定规则
  ///
  /// 1. 构造物理路径：有效落盘目录 + "/" + relPath
  ///    （有效目录统一取 [DownloadTask.effectiveDir]，savePath 已含包层目录；
  ///    relPath 已含种子根目录段，文件本名不随判重改变）
  /// 2. 检查物理文件是否存在
  /// 3. 文件存在 → downloaded
  ///    文件不存在 + 任务已完成 → invalid（失效）
  ///    文件不存在 + 任务未完成 → notDownloaded
  static FileStatus _resolveStatus(DownloadTask task, String relPath) {
    final physicalPath = '${task.effectiveDir}/$relPath';
    final exists = File(physicalPath).existsSync();
    if (exists) return FileStatus.downloaded;

    final isCompleted = task.taskStatus == TaskStatus.completed;
    return isCompleted ? FileStatus.invalid : FileStatus.notDownloaded;
  }
}
