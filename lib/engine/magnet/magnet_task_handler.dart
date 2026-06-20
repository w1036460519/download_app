import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:download_app/database_manager.dart';
import 'package:download_app/download_task.dart';
import 'package:download_app/log_manager.dart';
import 'package:download_app/task_handler.dart';
import 'package:download_app/task_manager.dart';
import 'package:download_app/task_status.dart';

import 'magnet_wrapper_binding.dart';

/// Torrent 任务处理器
///
/// 管理 Torrent Session 和 Torrent 任务的增删改查。
/// 调用层无需持有 session 和 handle 指针，通过 infoHash 标识任务。
class MagnetTaskHandler implements TaskHandler {
  static MagnetTaskHandler? _instance;

  static MagnetTaskHandler get instance => _instance ??= MagnetTaskHandler._();

  MagnetTaskHandler._();

  /// Alert 处理定时器（每 1 秒）
  Timer? _alertProcessTimer;

  /// Session 是否已初始化
  bool _initialized = false;

  /// 监听端口
  int _listenPort = 0;

  @override
  int get taskType => DownloadTaskType.torrent;

  /// 同时处理 torrent 文件和 magnet 磁力链接
  @override
  Set<int> get taskTypes => {DownloadTaskType.torrent, DownloadTaskType.magnet};

  @override
  Future<void> initialize() async {
    MagnetWrapperBinding.initialize();

    if (_initialized) {
      LogManager.instance.i('Torrent Session 已存在且有效，跳过初始化');
      return;
    }

    // 初始化包装器
    _listenPort = MagnetWrapperBinding.init(
      port: 0,
      logCallback: (level, message) {
        if (level == TwLogLevel.error) {
          LogManager.instance.e('[C端] $message');
        } else {
          LogManager.instance.i('[C端] $message');
        }
      },
    );

    if (_listenPort <= 0) {
      LogManager.instance.e('Torrent Session 创建失败');
      return;
    }

    _initialized = true;
    LogManager.instance.i('Torrent Session 创建成功，监听端口: $_listenPort');

    // 加载数据库中未完成的任务到 session
    await _loadDownloadingTasks();

    // 启动定时任务
    _startTimers();
  }

  /// 启动定时任务
  ///
  /// - Alert 处理定时器：每 1 秒处理一次 alert 队列
  void _startTimers() {
    // Alert 处理定时器
    _alertProcessTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _processAlertsWithTasks();
    });

    LogManager.instance.i('定时任务已启动');
  }

  /// 处理 alert 队列（通过 TaskManager 获取任务）
  Future<void> _processAlertsWithTasks() async {
    if (TaskManager.instance.isEmpty) return;

    await processAlerts();
  }

  /// 停止定时任务
  void _stopTimers() {
    _alertProcessTimer?.cancel();
    _alertProcessTimer = null;
    LogManager.instance.i('定时任务已停止');
  }

  /// 加载下载中的任务到 session
  ///
  /// 从 TaskManager 获取任务，恢复之前的下载任务
  Future<void> _loadDownloadingTasks() async {
    // 从 TaskManager 获取 Torrent 系的全部任务（torrent 文件 + magnet 链接）
    final tasks = TaskManager.instance.tasks
        .where((t) => DownloadTaskType.isTorrentBased(t.taskType))
        .toList();
    if (tasks.isEmpty) return;

    // 过滤待下载的任务
    final incompleteTasks = tasks
        .where(
          (t) =>
              t.taskStatus == TaskStatus.downloading ||
              t.taskStatus == TaskStatus.paused,
        )
        .toList();

    if (incompleteTasks.isEmpty) return;

    LogManager.instance.i('发现 ${incompleteTasks.length} 个待下载任务，开始恢复...');

    for (final task in incompleteTasks.where((t) => t.id != null)) {
      await loadTask(task.id!);
    }

    LogManager.instance.i('未完成任务恢复完成');
  }

  @override
  void destroy() {
    // 停止定时任务
    _stopTimers();

    // 销毁 session
    MagnetWrapperBinding.sessionDestroy();
    _initialized = false;
    _listenPort = 0;

    _instance = null;
    LogManager.instance.i('Torrent Session 已销毁');
  }

  @override
  Future<Set<String>> createTasks(
    List<String> sources,
    String savePath, {
    List<String>? trackers,
  }) async {
    if (!_initialized) return {};

    final infoHashes = <String>{};

    for (final source in sources) {
      final isMagnet = source.trimLeft().toLowerCase().startsWith('magnet:');

      // 获取 infoHash
      String? infoHash;
      if (isMagnet) {
        infoHash = MagnetWrapperBinding.magnetLinkToInfoHash(source);
      } else {
        // 文件路径需要先检查是否存在
        final file = File(source);
        if (!await file.exists()) {
          LogManager.instance.w('Torrent 文件不存在: $source');
          continue;
        }
        infoHash = MagnetWrapperBinding.torrentFileToInfoHash(source);
      }

      if (infoHash == null) {
        LogManager.instance.w('无法解析 infoHash: $source');
        continue;
      }

      // 检查任务是否已存在（基于 infoHash）
      final existingMap = await DatabaseManager.getTaskByInfoHash(infoHash);
      if (existingMap != null) {
        final existingTask = createFromMap(existingMap);
        if (existingTask != null) {
          infoHashes.add(infoHash);
          // 更新时间并前移已存在任务
          await DatabaseManager.updateAddedTime(infoHash, DateTime.now());
          TaskManager.instance.moveToFront(infoHash);
          LogManager.instance.i(
            '任务已存在，更新时间并前移: ${existingTask.name} (infoHash: $infoHash)',
          );
          continue;
        }
      }

      // 不存在则创建新任务
      // 使用 wrapper 添加任务
      final addedInfoHash = MagnetWrapperBinding.taskAdd(
        TaskParams(
          savePath: savePath,
          magnetLink: isMagnet ? source : null,
          torrentFile: isMagnet ? null : source,
          trackers: trackers,
          autoStart: false,
        ),
      );

      if (addedInfoHash == null) {
        LogManager.instance.e('添加任务失败: $source');
        continue;
      }

      // 获取任务状态来获取名称
      final stateInfo = MagnetWrapperBinding.taskGetStatus(addedInfoHash);
      String taskName = stateInfo?.name ?? addedInfoHash;

      // 根据类型设置初始状态：
      // - Torrent 文件：队列中（等待用户选择文件）
      // - 磁力链接：解析中（等待元数据）
      final initialStatus = isMagnet ? TaskStatus.parsing : TaskStatus.queued;

      // 根据链接类型创建对应的任务模型
      final DownloadTask task;
      if (isMagnet) {
        task = MagnetDownloadTask(
          name: taskName,
          sourceType: MagnetSourceType.link,
          magnetUri: source,
          savePath: savePath,
          taskStatus: initialStatus,
          infoHash: addedInfoHash,
          createTime: DateTime.now(),
        );
      } else {
        task = MagnetDownloadTask(
          name: taskName,
          sourceType: MagnetSourceType.file,
          torrentPath: source,
          savePath: savePath,
          taskStatus: initialStatus,
          infoHash: addedInfoHash,
          createTime: DateTime.now(),
        );
      }

      await DatabaseManager.insertOrUpdateTask(task);
      TaskManager.instance.addTask(task);

      // 文件任务：获取磁力链接并保存到数据库
      if (!isMagnet) {
        final magnetLink = MagnetWrapperBinding.taskGetMagnetLink(
          addedInfoHash,
        );
        if (magnetLink != null) {
          await DatabaseManager.updateMagnetUriByInfoHash(
            addedInfoHash,
            magnetLink,
          );
          LogManager.instance.i('保存磁力链接: $taskName (infoHash: $addedInfoHash)');
        }
      }

      LogManager.instance.i(
        '添加任务: $taskName (infoHash: $addedInfoHash, 状态: ${isMagnet ? "解析中" : "队列中"})',
      );

      infoHashes.add(addedInfoHash);
    }

    return infoHashes;
  }

  @override
  Future<void> pauseTask(DownloadTask task) async {
    if (!DownloadTaskType.isTorrentBased(task.taskType)) return;
    if (task.infoHash == null) return;

    // 跳过已完成任务
    if (task.taskStatus == TaskStatus.completed) {
      return;
    }

    final result = MagnetWrapperBinding.taskPause(task.infoHash!);
    if (result == 1) {
      LogManager.instance.i('暂停: ${task.name}');
    } else {
      LogManager.instance.w('暂停失败: ${task.name}');
    }
  }

  @override
  Future<void> enqueueTask(DownloadTask task) async {
    if (!DownloadTaskType.isTorrentBased(task.taskType)) return;

    // 设置状态为队列中，等待下载调度
    task.taskStatus = TaskStatus.queued;
    await task.saveTaskStatus();
    TaskManager.instance.notifyChanged();

    LogManager.instance.i('加入队列: ${task.name}');
  }

  @override
  Future<bool> resumeTask(DownloadTask task, {List<String>? trackers}) async {
    if (!DownloadTaskType.isTorrentBased(task.taskType)) return false;
    if (task.infoHash == null) return false;

    // 先尝试直接恢复（handle 已存在时）
    final result = MagnetWrapperBinding.taskResume(task.infoHash!);
    if (result == 1) {
      LogManager.instance.i('继续下载: ${task.name}');
      return true;
    }

    // 如果 C 层没有 handle，从数据库获取完整数据后重新添加并自动开始
    LogManager.instance.i('任务不在 session 中，尝试重新添加: ${task.name}');

    bool reload = await loadTask(task.id!);
    if (reload) {
      LogManager.instance.i('恢复任务成功: ${task.name}');
      return true;
    } else {
      LogManager.instance.w('恢复任务失败: ${task.name}');
      return false;
    }
  }

  @override
  Future<void> deleteTask(DownloadTask task, {bool deleteFiles = false}) async {
    if (!DownloadTaskType.isTorrentBased(task.taskType)) return;
    if (task.infoHash == null) return;

    // 1. 从 session 移除任务
    MagnetWrapperBinding.taskRemove(task.infoHash!);

    // 2. 清理数据库中的数据
    if (task.id != null) {
      await DatabaseManager.deleteTask(task.id!);
    }
    await DatabaseManager.deleteResumeData(task.infoHash!);

    // 3. 从 TaskManager 同步移除
    TaskManager.instance.removeTask(task.infoHash!);

    // 4. 如果需要删除文件，删除 savePath/name 目录
    if (deleteFiles) {
      final taskDir = Directory('${task.savePath}/${task.name}');
      if (await taskDir.exists()) {
        await taskDir.delete(recursive: true);
        LogManager.instance.i('删除任务及文件: ${task.name}');
        return;
      }
    }

    LogManager.instance.i('删除任务: ${task.name}');
  }

  @override
  Future<bool> loadTask(int id) async {
    final map = await DatabaseManager.getTaskById(id);
    if (map == null) {
      LogManager.instance.w('任务 ID $id 在数据库中不存在，跳过恢复');
      return false;
    }

    final infoHash = map['infoHash'] as String?;
    final taskName = map['name'] as String?;
    final taskStatus = map['taskStatus'] as int?;
    final savePath = map['savePath'] as String?;
    final magnetUri = map['magnetUri'] as String?;
    if (infoHash == null) {
      LogManager.instance.w('任务 $taskName 缺少 infoHash，跳过恢复');
      return false;
    }

    // 跳过已完成任务
    if (taskStatus == TaskStatus.completed.value) {
      return false;
    }

    Uint8List? resumeData = await DatabaseManager.getResumeData(infoHash);

    try {
      String? resultInfoHash = MagnetWrapperBinding.taskAdd(
        TaskParams(
          savePath: savePath,
          torrentFile: null,
          infoHash: infoHash,
          magnetLink: magnetUri,
          resumeData: resumeData,
          autoStart: true,
        ),
      );

      if (resultInfoHash != null) {
        final resumeText = resumeData != null ? '（含 resume data）' : '';
        LogManager.instance.i('恢复任务: $taskName $resumeText');
        return true;
      } else {
        LogManager.instance.e('恢复任务失败: $taskName');
        // 更新任务状态为失败
        final task = TaskManager.instance[infoHash];
        if (task != null) {
          task.taskStatus = TaskStatus.error;
          await task.saveTaskStatus();
        }
      }
    } catch (e) {
      LogManager.instance.e('恢复任务异常: $taskName, 错误: $e');
      // 更新任务状态为失败
      final task = TaskManager.instance[infoHash];
      if (task != null) {
        task.taskStatus = TaskStatus.error;
        await task.saveTaskStatus();
      }
    }
    return false;
  }

  @override
  DownloadTask? createFromMap(Map<String, dynamic> map) {
    final taskType = map['taskType'] as int? ?? DownloadTaskType.magnet;
    if (!DownloadTaskType.isTorrentBased(taskType)) return null;
    return MagnetDownloadTask.fromMap(map);
  }

  // ========== Alert 处理相关 ==========

  /// 处理 alert 队列
  /// 返回是否有状态更新（需要 UI 刷新）
  Future<bool> processAlerts() async {
    final alerts = MagnetWrapperBinding.getAlerts();
    if (alerts.isEmpty) {
      return false;
    }
    bool hasUpdate = false;

    for (final alert in alerts) {
      final updated = await _handleAlert(alert);
      if (updated) hasUpdate = true;
    }

    // 批量通知：所有 alert 处理完毕后，统一触发一次 UI 刷新
    if (hasUpdate) {
      TaskManager.instance.notifyChanged();
    }

    return hasUpdate;
  }

  Future<bool> _handleAlert(TwAlert alert) async {
    bool hasUpdate = false;

    switch (alert.alertType) {
      case TwAlertType.finished:
        await _handleFinishedAlert(alert);
        hasUpdate = true;
        break;
      case TwAlertType.alertError:
        await _handleErrorAlert(alert);
        break;
      case TwAlertType.paused:
        await _handlePausedAlert(alert);
        break;
      case TwAlertType.resumed:
        await _handleResumedAlert(alert);
        break;
      case TwAlertType.stateUpdate:
        await _handleStateUpdateAlert(alert);
        hasUpdate = true;
        break;
      case TwAlertType.saveResumeData:
        await _handleSaveResumeDataAlert(alert);
        break;
      case TwAlertType.metadataReceived:
        await _handleMetadataReceivedAlert(alert);
        break;
      case TwAlertType.metadataFailed:
        await _handleMetadataFailedAlert(alert);
        break;
    }

    return hasUpdate;
  }

  /// 处理元数据接收失败事件
  Future<void> _handleMetadataFailedAlert(TwAlert alert) async {
    final infoHash = alert.infoHash;
    if (infoHash == null) return;

    final task = TaskManager.instance[infoHash];
    if (task != null) {
      LogManager.instance.e('元数据接收失败: ${task.name}');

      // 更新内存中的状态为失败
      task.taskStatus = TaskStatus.error;
      await task.saveTaskStatus();
    }
  }

  /// 处理元数据接收成功事件
  Future<void> _handleMetadataReceivedAlert(TwAlert alert) async {
    final infoHash = alert.infoHash;
    if (infoHash == null) return;

    final task = TaskManager.instance[infoHash];
    if (task != null) {
      LogManager.instance.i('元数据接收成功: ${task.name}');

      // 更新内存中的状态为队列中（等待用户选择文件）
      task.taskStatus = TaskStatus.queued;
      await task.saveTaskStatus();
    }
  }

  Future<void> _handleFinishedAlert(TwAlert alert) async {
    final infoHash = alert.infoHash;
    if (infoHash == null) return;

    final task = TaskManager.instance[infoHash];
    if (task != null) {
      LogManager.instance.i('下载完成: ${task.name}');

      // 更新内存中的状态
      task.taskStatus = TaskStatus.completed;
      task.progress = 1.0;

      await task.save();
    }
  }

  Future<void> _handleErrorAlert(TwAlert alert) async {
    final infoHash = alert.infoHash;
    final errorMessage = alert.errorMessage;
    if (infoHash == null) return;

    final task = TaskManager.instance[infoHash];
    if (task != null) {
      LogManager.instance.e('任务错误: ${task.name} - $errorMessage');

      task.taskStatus = TaskStatus.error;
      await task.saveTaskStatus();
    }
  }

  Future<void> _handlePausedAlert(TwAlert alert) async {
    final infoHash = alert.infoHash;
    if (infoHash == null) return;

    final task = TaskManager.instance[infoHash];
    if (task != null) {
      LogManager.instance.i('已暂停: ${task.name}');

      task.taskStatus = TaskStatus.paused;
      await task.saveTaskStatus();
    }
  }

  Future<void> _handleResumedAlert(TwAlert alert) async {
    final infoHash = alert.infoHash;
    if (infoHash == null) return;

    final task = TaskManager.instance[infoHash];
    if (task != null) {
      LogManager.instance.i('已恢复: ${task.name}');

      task.taskStatus = TaskStatus.downloading;
      await task.saveTaskStatus();
    }
  }

  Future<void> _handleStateUpdateAlert(TwAlert alert) async {
    final stateInfos = alert.taskStateInfos;
    if (stateInfos.isEmpty) return;

    for (final stateInfo in stateInfos) {
      final infoHash = stateInfo.infoHash;
      if (infoHash == null) continue;

      final task = TaskManager.instance[infoHash];
      if (task == null) continue;

      // 映射任务状态
      TaskStatus taskStatus;
      switch (stateInfo.taskStatus) {
        case TwTaskStatus.downloading:
          taskStatus = TaskStatus.downloading;
          break;
        case TwTaskStatus.parsing:
          taskStatus = TaskStatus.parsing;
          break;
        case TwTaskStatus.paused:
          taskStatus = TaskStatus.paused;
          break;
        case TwTaskStatus.completed:
          taskStatus = TaskStatus.completed;
          break;
        case TwTaskStatus.error:
          taskStatus = TaskStatus.error;
          break;
        default:
          taskStatus = TaskStatus.downloading;
      }

      // 更新任务状态字段
      task.taskStatus = taskStatus;
      task.progress = stateInfo.progress >= 0 ? stateInfo.progress : -1.0;
      task.downloadRate = stateInfo.downloadRate;
      task.uploadRate = stateInfo.uploadRate;
      task.totalDone = stateInfo.totalWantedDone >= 0
          ? stateInfo.totalWantedDone
          : -1;
      task.totalSize = stateInfo.totalWanted > 0 ? stateInfo.totalWanted : -1;

      // 持久化状态和进度
      if (task.id != null) {
        await task.save();
      }
    }
  }

  Future<void> _handleSaveResumeDataAlert(TwAlert alert) async {
    final infoHash = alert.infoHash;
    final resumeData = alert.resumeData;
    if (infoHash == null || resumeData == null) return;
    await DatabaseManager.saveResumeData(infoHash, resumeData);
  }

  // ========== 全局控制 ==========

  /// 暂停所有任务
  void pauseAll() {
    final tasks = TaskManager.instance.getTasksByTypes(taskTypes);
    if (tasks.isEmpty) return;

    for (final task in tasks) {
      if (task.infoHash != null && task.taskStatus != TaskStatus.completed) {
        MagnetWrapperBinding.taskPause(task.infoHash!);
      }
    }
    LogManager.instance.i('全部暂停');
  }

  /// 继续所有任务
  Future<void> resumeAll() async {
    final tasks = TaskManager.instance.getTasksByTypes(taskTypes);
    if (tasks.isEmpty) return;

    for (final task in tasks) {
      if (task.infoHash != null && task.taskStatus != TaskStatus.completed) {
        // 将任务状态修改为队列中（真实加载由 download_manager 控制并发）
        task.taskStatus = TaskStatus.queued;
        await task.saveTaskStatus();
      }
    }
    TaskManager.instance.notifyChanged();
    LogManager.instance.i('全部开始');
  }

  // ========== Torrent Info ==========

  /// 从任务获取文件信息列表
  Future<List<Map<String, dynamic>>> getTorrentInfo(DownloadTask task) async {
    if (task.infoHash == null) return [];

    final stateInfo = MagnetWrapperBinding.taskGetStatus(task.infoHash!);
    if (stateInfo == null) return [];

    return stateInfo.files
        .map(
          (f) => {
            'index': f.index,
            'path': f.name ?? '',
            'size': f.size,
            'sizeFormatted': _formatBytes(f.size),
          },
        )
        .toList();
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(2)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
