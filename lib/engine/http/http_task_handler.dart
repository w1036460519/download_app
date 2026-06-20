import 'dart:async';
import 'dart:io';

import 'package:download_app/database_manager.dart';
import 'package:download_app/download_task.dart';
import 'package:download_app/log_manager.dart';
import 'package:download_app/task_handler.dart';
import 'package:download_app/task_manager.dart';
import 'package:download_app/task_status.dart';
import 'package:download_app/utils/str_util.dart';

import 'download_wrapper_binding.dart';

/// HTTP 任务处理器
///
/// 基于 download_wrapper.dylib (libcurl) 实现 HTTP 下载。
/// 使用 URL 作为任务唯一标识（幂等键），映射到 DownloadTask.infoHash 字段。
///
/// 持久化策略：
/// - 控制状态（pause/resume）→ [DownloadTask.saveTaskStatus]
/// - 进度回调 → [DownloadTask.save] + 分片保存
/// - 扩展字段（etag 等）→ [DatabaseManager.updateHttpExtensionFields]
class HttpTaskHandler implements TaskHandler {
  static HttpTaskHandler? _instance;

  static HttpTaskHandler get instance => _instance ??= HttpTaskHandler._();

  HttpTaskHandler._();

  /// 是否已初始化
  bool _initialized = false;

  @override
  int get taskType => DownloadTaskType.http;

  @override
  Set<int> get taskTypes => {DownloadTaskType.http};

  @override
  Future<void> initialize() async {
    if (_initialized) {
      LogManager.instance.i('HTTP Downloader 已初始化，跳过');
      return;
    }

    // 初始化 FFI 库
    DownloadWrapperBinding.initialize();

    // 配置 Downloader
    final result = DownloadWrapperBinding.setConfig(
      defaultParts: 4,
      maxRetries: 10,
      logLevel: DwLogLevel.info,
      statusCallbackIntervalMs: 1000,
    );

    if (result != 0) {
      LogManager.instance.e('HTTP Downloader 配置失败');
      return;
    }

    // 注册进度回调
    DownloadWrapperBinding.setProgressCallback(_onProgress);

    // 注册日志回调
    DownloadWrapperBinding.setLogCallback((level, message, traceId, timestamp) {
      // 使用 C 层传入的原始时间戳（Unix 毫秒）保留日志时间
      final time = DateTime.fromMillisecondsSinceEpoch(timestamp);
      final tag = traceId.isNotEmpty ? ' [$traceId]' : '';
      final line = '[HTTP]$tag $message';
      switch (level) {
        case DwLogLevel.debug:
          LogManager.instance.d(line, time: time);
        case DwLogLevel.info:
          LogManager.instance.i(line, time: time);
        case DwLogLevel.error:
          LogManager.instance.e(line, time: time);
      }
    });

    _initialized = true;
    LogManager.instance.i('HTTP Downloader 初始化成功');

    // 恢复下载中的任务
    await _loadDownloadingTasks();
  }

  /// 进度回调处理
  ///
  /// 职责分层：
  /// 1. 更新内存中的 HttpDownloadTask（UI 实时刷新）
  /// 2. 持久化：task.save()（状态+进度） + 分片保存 + 扩展字段保存
  void _onProgress(HttpDownloadTask httpTask) {
    final url = httpTask.url;
    if (StrUtil.isBlank(url)) return;

    final task = TaskManager.instance[url];
    if (task == null || task.id == null) return;

    final taskStatus = httpTask.taskStatus;

    // 更新任务状态和进度
    task.taskStatus = taskStatus;
    task.progress = httpTask.progress >= 0 ? httpTask.progress : -1.0;
    task.totalSize = httpTask.totalSize > 0 ? httpTask.totalSize : -1;
    task.totalDone = httpTask.totalDone >= 0 ? httpTask.totalDone : -1;
    task.downloadRate = httpTask.downloadRate >= 0 ? httpTask.downloadRate : -1;
    task.uploadRate = -1;
    task.filename = httpTask.filename;

    // 更新分片进度
    if (httpTask.taskParts.isNotEmpty) {
      task.taskParts = List<DownloadPartTask>.from(httpTask.taskParts);
    }

    TaskManager.instance.notifyChanged();

    DatabaseManager.updateHttpTaskProgress(
      task.id!,
      taskStatus: httpTask.taskStatus,
      progress: httpTask.progress,
      totalSize: httpTask.totalSize,
      totalDone: httpTask.totalDone,
      supportRange: httpTask.supportRange,
      etag: httpTask.etag,
      lastModified: httpTask.lastModified,
      probing: httpTask.probing,
      filename: httpTask.filename,
    );

    // 分片表单独保存（先删旧分片再批量插入，内部事务保证原子性）
    if (httpTask.taskParts.isNotEmpty) {
      // FFI 层构造时 taskId 默认为 0，保存前修正为实际 taskId
      final partsWithId = httpTask.taskParts.map((p) {
        final part = p as HttpDownloadPartTask;
        return HttpDownloadPartTask(
          taskId: task.id!,
          index: part.index,
          progress: part.progress,
          start: part.start,
          end: part.end,
          done: part.done,
          speed: part.speed,
          status: part.status,
          reason: part.reason,
        );
      }).toList();
      DatabaseManager.saveTaskParts(task.id!, partsWithId);
    }
  }

  /// 合并已完成区间重叠的分片，用于 UI 展示
  ///
  /// 合并规则：按 [start] 升序排序后，若前一分片的已完成区间
  /// [start, start+done) 与后一分片的 [start] 重叠或相邻，则合并：
  /// - 保留前一个的 [index] 和 [start]
  /// - [done] 取两者中覆盖范围更大的值
  /// 合并结果只保留 index / start / done，供 UI 展示使用
  List<DownloadPartTask> _mergeTaskParts(List<DownloadPartTask> parts) {
    if (parts.isEmpty) return [];

    // 按 start 升序（start 为 -1 的排到最后）
    final sorted = [...parts]
      ..sort((a, b) {
        if (a.start < 0) return 1;
        if (b.start < 0) return -1;
        return a.start.compareTo(b.start);
      });

    final result = <DownloadPartTask>[];
    for (final p in sorted) {
      // start 或 done 为 -1 表示还未分配，直接保留
      if (p.start < 0 || p.done < 0) {
        result.add(
          DownloadPartTask(
            taskId: p.taskId,
            index: p.index,
            start: p.start,
            done: p.done,
          ),
        );
        continue;
      }

      if (result.isEmpty) {
        result.add(
          DownloadPartTask(
            taskId: p.taskId,
            index: p.index,
            start: p.start,
            done: p.done,
          ),
        );
        continue;
      }

      final last = result.last;
      // 已完成区间是否重叠或相邻： last.start + last.done >= p.start
      if (last.start >= 0 &&
          last.done >= 0 &&
          last.start + last.done >= p.start) {
        // 合并： done 取覆盖范围更大的值
        final mergedEnd = p.start + p.done;
        final lastEnd = last.start + last.done;
        last.done = mergedEnd > lastEnd ? mergedEnd - last.start : last.done;
      } else {
        result.add(
          DownloadPartTask(
            taskId: p.taskId,
            index: p.index,
            start: p.start,
            done: p.done,
          ),
        );
      }
    }
    return result;
  }

  /// 恢复下载中的任务
  Future<void> _loadDownloadingTasks() async {
    final tasks = TaskManager.instance.getTasksByType(DownloadTaskType.http);
    if (tasks.isEmpty) return;

    final incompleteTasks = tasks
        .where(
          (t) =>
              t.taskStatus == TaskStatus.downloading ||
              t.taskStatus == TaskStatus.queued,
        )
        .toList();

    if (incompleteTasks.isEmpty) return;

    LogManager.instance.i('发现 ${incompleteTasks.length} 个 HTTP 待下载任务，开始恢复...');

    for (final task in incompleteTasks.where((t) => t.id != null)) {
      await loadTask(task.id!);
    }

    LogManager.instance.i('HTTP 未完成任务恢复完成');
  }

  @override
  void destroy() {
    DownloadWrapperBinding.destroy();
    _initialized = false;
    _instance = null;
    LogManager.instance.i('HTTP Downloader 已销毁');
  }

  @override
  Future<Set<String>> createTasks(
    List<String> sources,
    String savePath, {
    List<String>? trackers,
  }) async {
    if (!_initialized) return {};

    final createdUrls = <String>{};

    for (final url in sources) {
      // 使用 URL 作为唯一标识（infoHash 字段）
      final existingMap = await DatabaseManager.getTaskByInfoHash(url);
      if (existingMap != null) {
        // 任务已存在，更新时间并前移
        createdUrls.add(url);
        await DatabaseManager.updateAddedTime(url, DateTime.now());
        TaskManager.instance.moveToFront(url);
        LogManager.instance.i('HTTP 任务已存在，前移: $url');
        continue;
      }

      // 从 URL 推断文件名
      final filename = _extractFilename(url);

      // 调用 C 库添加任务
      final result = DownloadWrapperBinding.addTask(
        url: url,
        outputPath: savePath,
        filename: filename,
        traceId: url,
      );

      if (result.code != DwReason.none) {
        LogManager.instance.e('添加 HTTP 任务失败: $url, ${result.message}');
        continue;
      }

      // 创建任务并持久化
      final task = HttpDownloadTask(
        name: filename ?? _shortenUrl(url),
        url: url,
        savePath: savePath,
        filename: filename,
        infoHash: url,
        taskStatus: TaskStatus.downloading,
      );

      await DatabaseManager.insertOrUpdateTask(task);
      TaskManager.instance.addTask(task);

      LogManager.instance.i('添加 HTTP 任务: ${task.name} ($url)');
      createdUrls.add(url);
    }

    return createdUrls;
  }

  @override
  Future<void> pauseTask(DownloadTask task) async {
    if (task.taskType != DownloadTaskType.http) return;
    if (task.infoHash == null) return;
    if (task.taskStatus == TaskStatus.completed) return;

    final result = DownloadWrapperBinding.pauseTask(task.infoHash!);
    if (result.code == DwReason.none) {
      task.taskStatus = TaskStatus.paused;
      await task.saveTaskStatus();
      TaskManager.instance.notifyChanged();
      LogManager.instance.i('暂停 HTTP 任务: ${task.name}');
    } else {
      LogManager.instance.w('暂停 HTTP 任务失败: ${task.name}, ${result.message}');
    }
  }

  @override
  Future<void> enqueueTask(DownloadTask task) async {
    if (task.taskType != DownloadTaskType.http) return;

    // HTTP 任务不使用队列，直接恢复
    task.taskStatus = TaskStatus.queued;
    await task.saveTaskStatus();
    TaskManager.instance.notifyChanged();
    LogManager.instance.i('HTTP 任务加入队列: ${task.name}');
  }

  @override
  Future<bool> resumeTask(DownloadTask task, {List<String>? trackers}) async {
    if (task.taskType != DownloadTaskType.http) return false;
    if (task.infoHash == null) return false;

    // HTTP resume：重新 addTask，C 库内部会做续传
    final filename = _extractFilename(task.infoHash!);
    final result = DownloadWrapperBinding.addTask(
      url: task.infoHash!,
      outputPath: task.savePath,
      filename: filename,
      traceId: task.infoHash!,
    );

    if (result.code == DwReason.none) {
      LogManager.instance.i('恢复 HTTP 任务: ${task.name}');
      return true;
    } else {
      LogManager.instance.w('恢复 HTTP 任务失败: ${task.name}, ${result.message}');
      return false;
    }
  }

  @override
  Future<void> deleteTask(DownloadTask task, {bool deleteFiles = false}) async {
    if (task.taskType != DownloadTaskType.http) return;
    if (task.infoHash == null) return;

    // 从 C 层删除
    DownloadWrapperBinding.deleteTask(task.infoHash!);

    // 从数据库删除（含分片数据）
    if (task.id != null) {
      await DatabaseManager.deleteTask(task.id!);
    }

    // 从 TaskManager 移除
    TaskManager.instance.removeTask(task.infoHash!);

    // 如需删除文件
    if (deleteFiles) {
      final filename = _extractFilename(task.infoHash!) ?? task.name;
      final file = File('${task.savePath}/$filename');
      if (await file.exists()) {
        await file.delete();
        LogManager.instance.i('删除 HTTP 任务及文件: ${task.name}');
        return;
      }
    }

    LogManager.instance.i('删除 HTTP 任务: ${task.name}');
  }

  @override
  Future<bool> loadTask(int id) async {
    final map = await DatabaseManager.getTaskById(id);
    if (map == null) {
      LogManager.instance.w('HTTP 任务 ID $id 在数据库中不存在');
      return false;
    }

    final task = createFromMap(map);
    if (task == null) return false;

    // 重新提交到 C 库
    final filename = _extractFilename(task.infoHash!);
    final result = DownloadWrapperBinding.addTask(
      url: task.infoHash!,
      outputPath: task.savePath,
      filename: filename,
      traceId: task.infoHash!,
    );

    if (result.code == DwReason.none) {
      LogManager.instance.i('加载 HTTP 任务到 session: ${task.name}');
      return true;
    } else {
      LogManager.instance.w('加载 HTTP 任务失败: ${task.name}, ${result.message}');
      return false;
    }
  }

  @override
  DownloadTask? createFromMap(Map<String, dynamic> map) {
    final taskType = map['taskType'] as int? ?? DownloadTaskType.torrent;
    if (taskType != DownloadTaskType.http) return null;
    return HttpDownloadTask.fromMap(map);
  }

  // ========== 工具方法 ==========

  /// 从 URL 提取文件名
  String? _extractFilename(String url) {
    try {
      final uri = Uri.parse(url);
      final pathSegments = uri.pathSegments;
      if (pathSegments.isNotEmpty) {
        final last = pathSegments.last;
        if (last.isNotEmpty && last.contains('.')) {
          return Uri.decodeComponent(last);
        }
      }
    } catch (_) {}
    return null;
  }

  /// 缩短 URL 用于显示名称
  String _shortenUrl(String url) {
    try {
      final uri = Uri.parse(url);
      final host = uri.host;
      final path = uri.path;
      if (path.length > 30) {
        return '$host/...${path.substring(path.length - 20)}';
      }
      return '$host$path';
    } catch (_) {
      if (url.length > 50) {
        return '${url.substring(0, 50)}...';
      }
      return url;
    }
  }
}
