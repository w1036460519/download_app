import 'dart:io';

import 'package:download_app/download_task.dart';
import 'package:download_app/task_status.dart';
import 'package:path/path.dart' as p;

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

  /// 完整物理路径（由 wrapper 侧计算，可能为空串）
  final String fullPath;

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
    this.fullPath = '',
    this.offset = 0,
    this.downloadedBytes = 0,
  });

  /// 从 FFI 数据构造并判定物理状态
  ///
  /// [task] 所属任务，仅用于判断完成态；物理路径直接取 wrapper 侧的 fullPath。
  /// [file] FFI 返回的文件信息。
  factory TaskFileInfo.fromDwFile(DownloadTask task, DwFileInfoData file) {
    final fullPath = file.fullPath.isNotEmpty
        ? file.fullPath
        : p.join(task.effectiveDir, file.relPath);
    return TaskFileInfo(
      index: file.index,
      name: file.relPath,
      fullPath: fullPath,
      size: file.size,
      status: _resolveStatus(task, fullPath),
      offset: file.offset,
      downloadedBytes: file.downloadedBytes,
    );
  }

  /// 从磁盘扫描结果构造并判定物理状态
  ///
  /// 下钻展示物理路径中的文件（产品语义）：[relPath] 为相对落盘根目录的路径，
  /// [fullPath] 为完整物理路径，[size] 为磁盘文件字节。
  /// [meta] 为 parse_torrent_file 缓存中的元数据（可空），用于补齐 index/offset
  /// 与已下载字节数；未提供时 index 置 -1（无 torrent 索引语义）。
  factory TaskFileInfo.fromDisk(
    DownloadTask task, {
    required String relPath,
    required String fullPath,
    required int size,
    DwFileInfoData? meta,
  }) {
    return TaskFileInfo(
      index: meta?.index ?? -1,
      name: relPath,
      fullPath: fullPath,
      size: size,
      status: _resolveStatus(task, fullPath),
      offset: meta?.offset ?? 0,
      downloadedBytes: meta?.downloadedBytes ?? 0,
    );
  }

  /// 下载进度百分比（0.0 ~ 1.0），size <= 0 时返回 0.0
  double get progress => size > 0 ? downloadedBytes / size : 0.0;

  /// 展示名：取相对路径的最后一级
  String get displayName => p.basename(name);

  /// 状态判定规则
  ///
  /// 1. 物理路径取 wrapper 侧填充的 full_path；仅当其缺失时回退到
  ///    有效落盘目录 + 相对路径拼接（[DownloadTask.effectiveDir] 已含包层目录）
  /// 2. 文件存在 → downloaded
  ///    文件不存在 + 任务已完成 → invalid（失效）
  ///    文件不存在 + 任务未完成 → notDownloaded
  static FileStatus _resolveStatus(DownloadTask task, String fullPath) {
    if (fullPath.isNotEmpty && File(fullPath).existsSync()) {
      return FileStatus.downloaded;
    }
    final isCompleted = task.taskStatus == TaskStatus.completed;
    return isCompleted ? FileStatus.invalid : FileStatus.notDownloaded;
  }
}
