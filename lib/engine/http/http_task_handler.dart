import 'package:download_app/download_task.dart';
import 'package:download_app/log_manager.dart';
import 'package:download_app/settings_manager.dart';
import 'package:download_app/task_handler.dart';
import 'package:download_app/task_manager.dart';
import 'package:download_app/task_status.dart';

import 'download_wrapper_binding.dart';

/// HTTP 任务处理器
///
/// 基于 download_wrapper.dylib (libcurl) 实现 HTTP 下载。
/// 使用 URL 作为任务唯一标识（幂等键），映射到 DownloadTask.infoHash 字段。
///
/// 持久化与队列调度全部下沉到库内（dw_*）：本处理器仅负责
/// 提交（add/pause/resume/delete）与进度回调驱动内存态刷新，不触碰数据库。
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

    // 加载并绑定 FFI 库
    DownloadWrapperBinding.initialize();

    // 配置并初始化 Downloader（首次调用触发 dw_init，库内完成 DB 打开与任务恢复）
    final result = DownloadWrapperBinding.setConfig(
      defaultParts: 4,
      maxRetries: 10,
      maxConcurrentDownloads: SettingsManager.instance.maxConcurrentDownloads,
      logLevel: DwLogLevel.info,
      statusCallbackIntervalMs: 1000,
    );

    if (result != 0) {
      LogManager.instance.e('HTTP Downloader 配置失败');
      return;
    }

    // 注册 HTTP 进度回调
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
  }

  /// 进度回调处理
  ///
  /// 仅更新内存中的 HttpDownloadTask（UI 实时刷新），持久化由库内完成。
  void _onProgress(HttpDownloadTask httpTask) {
    final key = httpTask.key;
    if (key == null) return;

    final task = TaskManager.instance[key];
    if (task == null) return;

    // 更新任务状态和进度
    task.taskStatus = httpTask.taskStatus;
    task.progress = httpTask.progress >= 0 ? httpTask.progress : -1.0;
    task.totalSize = httpTask.totalSize > 0 ? httpTask.totalSize : -1;
    task.totalDone = httpTask.totalDone >= 0 ? httpTask.totalDone : -1;
    task.downloadRate = httpTask.downloadRate >= 0 ? httpTask.downloadRate : -1;
    task.uploadRate = -1;
    task.filename = httpTask.filename;
    // 同步 contentRoot
    if (httpTask.contentRoot.isNotEmpty) {
      task.contentRoot = httpTask.contentRoot;
    }

    TaskManager.instance.notifyChanged();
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
      // 文件名统一由库内解析（query filename > query name > 路径末段 + 唯一名去重），
      // 库内 add 不接受上层指定文件名；此处提取仅用于初始展示名。
      final displayName = _extractFilename(url);

      // 调用 C 库添加任务（库内落库，幂等：已存在则返回既有 id）
      final result = DownloadWrapperBinding.addTask(
        url: url,
        outputPath: savePath,
        traceId: url,
      );

      if (result.code != DwReason.none) {
        LogManager.instance.e('添加 HTTP 任务失败: $url, ${result.message}');
        continue;
      }

      // 库内回填的 TaskKey；HTTP 任务 naturalKey = url
      final key = result.key ?? TaskKey.http(url);

      // 任务已存在（库幂等返回既有 key）：前移到最新位置
      if (TaskManager.instance.contains(key)) {
        TaskManager.instance.moveToFront(key);
        createdUrls.add(url);
        LogManager.instance.i('HTTP 任务已存在，前移: $url');
        continue;
      }

      // 仅创建内存态任务用于展示；filename 留空，等库内定名后经进度回调回填
      final task = HttpDownloadTask(
        key: key,
        name: displayName ?? _shortenUrl(url),
        url: url,
        savePath: savePath,
        infoHash: url,
        taskStatus: TaskStatus.downloading,
      );

      TaskManager.instance.addTask(task);

      LogManager.instance.i('添加 HTTP 任务: ${task.name} ($url)');
      createdUrls.add(url);
    }

    return createdUrls;
  }

  @override
  Future<void> pauseTask(DownloadTask task) async {
    if (task.taskType != DownloadTaskType.http) return;
    final key = task.key;
    if (key == null) return;
    if (task.taskStatus == TaskStatus.completed) return;

    final result = DownloadWrapperBinding.pauseTask(key);
    if (result.code == DwReason.none) {
      // 乐观更新内存态，库内进度回调随后会做最终对账
      task.taskStatus = TaskStatus.paused;
      TaskManager.instance.notifyChanged();
      LogManager.instance.i('暂停 HTTP 任务: ${task.name}');
    } else {
      LogManager.instance.w('暂停 HTTP 任务失败: ${task.name}, ${result.message}');
    }
  }

  @override
  Future<bool> resumeTask(DownloadTask task, {List<String>? trackers}) async {
    if (task.taskType != DownloadTaskType.http) return false;
    final key = task.key;
    if (key == null) return false;

    // HTTP resume：库内按 key 回读全字段做续传与队列调度
    final result = DownloadWrapperBinding.resumeTask(key);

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
    final key = task.key;
    if (key == null) return;

    // 从 C 层删除（库内同步删除持久化记录；deleteFiles=true 时由库内待引擎
    // 释放资源后删除落盘文件，Dart 层不再直接操作磁盘）
    DownloadWrapperBinding.deleteTask(key, deleteFiles: deleteFiles);

    // 从 TaskManager 移除
    TaskManager.instance.removeTask(key);

    LogManager.instance.i(
      deleteFiles ? '删除 HTTP 任务及文件: ${task.name}' : '删除 HTTP 任务: ${task.name}',
    );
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
