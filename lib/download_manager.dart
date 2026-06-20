import 'dart:async';

import 'database_manager.dart';
import 'download_task.dart';
import 'settings_manager.dart';
import 'task_handler.dart';
import 'task_manager.dart';
import 'task_status.dart';

/// 下载管理器 - 统一管理不同类型的下载任务
/// 作为任务集合的统一入口，通过注册的 TaskHandler 处理具体任务
class DownloadManager {
  static DownloadManager? _instance;

  static DownloadManager get instance => _instance ??= DownloadManager._();

  List<String> trackers = [
    "udp://tracker.opentrackr.org:1337/announce",
    "http://tracker.opentrackr.org:1337/announce",
    "udp://open.demonii.com:1337/announce",
    "udp://open.stealth.si:80/announce",
    "https://torrent.tracker.durukanbal.com:443/announce",
    "udp://wepzone.net:6969/announce",
    "udp://tracker.wepzone.net:6969/announce",
    "udp://tracker.torrent.eu.org:451/announce",
    "udp://tracker.theoks.net:6969/announce",
    "udp://tracker.t-1.org:6969/announce",
    "udp://tracker.srv00.com:6969/announce",
    "udp://tracker.filemail.com:6969/announce",
    "udp://tracker.dler.org:6969/announce",
    "udp://tracker.darkness.services:6969/announce",
    "udp://tracker.corpscorp.online:80/announce",
    "udp://tracker-udp.gbitt.info:80/announce",
    "udp://t.overflow.biz:6969/announce",
    "udp://explodie.org:6969/announce",
    "udp://bittorrent-tracker.e-n-c-r-y-p-t.net:1337/announce",
    "https://tracker.zhuqiy.com:443/announce",
    "https://tracker.pmman.tech:443/announce",
    "https://tracker.moeblog.cn:443/announce",
    "https://tracker.gcrenwp.top:443/announce",
    "https://tracker.bt4g.com:443/announce",
    "https://tr.zukizuki.org:443/announce",
    "https://cny.fan:443/announce",
    "http://wepzone.net:6969/announce",
    "http://tracker2.dler.org:80/announce",
    "http://tracker.zhuqiy.com:80/announce",
    "http://tracker.wepzone.net:6969/announce",
    "http://tracker.tritan.gg:8080/announce",
    "http://tracker.skyts.net:6969/announce",
    "http://tracker.renfei.net:8080/announce",
    "http://tracker.mywaifu.best:6969/announce",
    "http://tracker.dler.org:6969/announce",
    "http://tracker.dler.com:6969/announce",
    "http://tracker.dhitechnical.com:6969/announce",
    "http://tracker.darkness.services:6969/announce",
    "http://tracker.bt4g.com:2095/announce",
    "http://tracker.23794.top:6969/announce",
    "http://tr.kxmp.cf:80/announce",
    "http://t.overflow.biz:6969/announce",
    "http://open.acgtracker.com:1096/announce",
    "http://lucke.fenesisu.moe:6969/announce",
    "http://extracker.dahrkael.net:6969/announce",
    "http://bvarf.tracker.sh:2086/announce",
    "http://bittorrent-tracker.e-n-c-r-y-p-t.net:1337/announce",
    "udp://utracker.ghostchu-services.top:6969/announce",
    "udp://udp.tracker.projectk.org:23333/announce",
    "udp://tracker.yume-hatsuyuki.moe:6969/announce",
    "udp://tracker.tvunderground.org.ru:3218/announce",
    "udp://tracker.tryhackx.org:6969/announce",
    "udp://tracker.torrust-demo.com:6969/announce",
    "udp://tracker.therarbg.to:6969/announce",
    "udp://tracker.qu.ax:6969/announce",
    "udp://tracker.plx.im:6969/announce",
    "udp://tracker.playground.ru:6969/announce",
    "udp://tracker.opentorrent.top:6969/announce",
    "udp://tracker.ixuexi.click:6969/announce",
    "udp://tracker.gmi.gd:6969/announce",
    "udp://tracker.fnix.net:6969/announce",
    "udp://tracker.flatuslifir.is:6969/announce",
    "udp://tracker.ducks.party:1984/announce",
    "udp://tracker.ddunlimited.net:6969/announce",
    "udp://tracker.bluefrog.pw:2710/announce",
    "udp://tracker.bittor.pw:1337/announce",
    "udp://tracker.1h.is:1337/announce",
    "udp://tracker-de-2.cutie.dating:1337/announce",
    "udp://tr4ck3r.duckdns.org:6969/announce",
    "udp://torrentclub.online:54123/announce",
    "udp://retracker.lanta.me:2710/announce",
    "udp://rekcart.duckdns.org:15480/announce",
    "udp://open.dstud.io:6969/announce",
    "udp://ns575949.ip-51-222-82.net:6969/announce",
    "udp://martin-gebhardt.eu:25/announce",
    "udp://leet-tracker.moe:1337/announce",
    "udp://ipv4announce.sktorrent.eu:6969/announce",
    "udp://evan.im:6969/announce",
    "udp://d40969.acod.regrucolo.ru:6969/announce",
    "udp://bandito.byterunner.io:6969/announce",
    "https://tracker.iperson.xyz:443/announce",
    "https://tracker.ghostchu-services.top:443/announce",
    "https://tr.nyacat.pw:443/announce",
    "https://t.213891.xyz:443/announce",
    "https://shahidrazi.online:443/announce",
    "http://tracker.tvunderground.org.ru:3218/announce",
    "http://tracker.qu.ax:6969/announce",
    "http://tracker.ghostchu-services.top:80/announce",
    "http://tr.nyacat.pw:80/announce",
    "http://tr.highstar.shop:80/announce",
    "http://aboutbeautifulgallopinghorsesinthegreenpasture.online:80/announce",
    "http://1337.abcvg.info:80/announce",
  ];

  DownloadManager._();

  /// 任务数据管理器
  final TaskManager taskManager = TaskManager.instance;

  /// 任务处理器映射表
  final Map<int, TaskHandler> _handlers = {};

  /// 下载调度定时器
  Timer? _downloadSchedulerTimer;

  /// 获取当前最大并发下载数（从设置管理器读取）
  int get _maxConcurrentDownloads =>
      SettingsManager.instance.maxConcurrentDownloads;

  /// 获取所有任务（按创建时间倒序）
  List<DownloadTask> get tasks => taskManager.tasks;

  /// 注册任务处理器
  ///
  /// handler 可支持多个 taskType（如 MagnetTaskHandler 同时处理 torrent 和 magnet），
  /// 会注册到每个类型对应的 Map 键下。
  void registerHandler(TaskHandler handler) {
    for (final type in handler.taskTypes) {
      _handlers[type] = handler;
    }
  }

  /// 注销任务处理器
  void unregisterHandler(int taskType) {
    _handlers.remove(taskType);
  }

  /// 获取指定类型的处理器
  TaskHandler? getHandler(int taskType) => _handlers[taskType];

  /// 初始化（空操作，handler 注册后再加载任务）
  Future<void> initialize() async {
    // 不在此加载任务，等待 handler 注册后再加载
  }

  /// 加载数据库中的任务（需要在 handler 注册后调用）
  Future<void> loadTasks() async {
    await _loadTasksFromDatabase();
  }

  /// 初始化所有处理器并启动下载调度
  Future<void> initializeHandlers() async {
    for (final handler in _handlers.values) {
      // await handler.initialize();
    }
    // startDownloadScheduler();
  }

  /// 启动下载调度定时任务
  ///
  /// 每 2 秒检查一次，若正在下载数少于阈值，
  /// 从队列中选择 createTime 最旧的任务调用 loadTask 真实开始下载
  void startDownloadScheduler() {
    _downloadSchedulerTimer?.cancel();
    _downloadSchedulerTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _tryStartQueuedTasks();
    });
  }

  /// 停止下载调度定时任务
  void stopDownloadScheduler() {
    _downloadSchedulerTimer?.cancel();
    _downloadSchedulerTimer = null;
  }

  /// 尝试启动队列中的任务
  Future<void> _tryStartQueuedTasks() async {
    final allTasks = taskManager.tasks;

    // 统计正在下载的任务数
    final downloadingCount = allTasks
        .where((t) => t.taskStatus == TaskStatus.downloading)
        .length;
    if (downloadingCount >= _maxConcurrentDownloads) return;

    // 找出队列中的任务，按 createTime 升序（最旧在前）
    final queuedTasks = allTasks
        .where((t) => t.taskStatus == TaskStatus.queued)
        .toList();
    if (queuedTasks.isEmpty) return;

    queuedTasks.sort((a, b) => a.createTime.compareTo(b.createTime));
    final task = queuedTasks.first;

    final handler = _handlers[task.taskType];
    if (handler == null) return;

    final success = await handler.resumeTask(task);
    final newStatus = success ? TaskStatus.downloading : TaskStatus.error;
    task.taskStatus = newStatus;
    await task.saveTaskStatus();
    taskManager.notifyChanged();
  }

  /// 销毁
  void destroy() {
    // 停止调度定时器
    stopDownloadScheduler();

    // 销毁所有处理器
    for (final handler in _handlers.values) {
      handler.destroy();
    }
    _handlers.clear();
    taskManager.clearTasks();
    _instance = null;
  }

  /// 从数据库加载任务列表（轻量模式，仅装载展示字段）
  ///
  /// 扩展字段（HTTP 的 etag/lastModified、Torrent 的 magnetUri 等）
  /// 不在启动时加载到内存，仅在下载中 / 详情页按需从数据库读取。
  Future<void> _loadTasksFromDatabase() async {
    final taskList = await DatabaseManager.getAllTasksLightweight();
    // 数据库已按 addedTime DESC 排序，批量加载到 TaskManager
    taskManager.loadAll(taskList);
  }

  /// 判断链接类型
  int _detectLinkType(String link) => DownloadTaskType.fromLink(link);

  /// 添加链接任务
  ///
  /// 支持输入包含多个链接的字符串（换行符分隔或简单拼接），
  /// 会自动展平并按每个独立链接分别创建任务。
  /// 根据链接类型自动选择对应的处理器。
  Future<Set<String>> addLinkTask(String input, String savePath) async {
    // 展平输入，解析出独立的 magnet/http/https 链接
    final sources = _flattenLinkSources(input);
    if (sources.isEmpty) return {};

    // 按任务类型分组
    final groupedSources = <int, List<String>>{};
    for (final source in sources) {
      final taskType = _detectLinkType(source);
      groupedSources.putIfAbsent(taskType, () => []).add(source);
    }

    // 按类型批量调用 createTasks
    final taskIdentity = <String>{};
    for (final entry in groupedSources.entries) {
      final handler = _handlers[entry.key];
      if (handler == null) continue;

      final result = await handler.createTasks(
        entry.value,
        savePath,
        trackers: trackers,
      );
      taskIdentity.addAll(result);
    }

    return taskIdentity;
  }

  /// 展平链接输入字符串
  ///
  /// 输入可能包含：
  /// - 单个 magnet / http / https 链接
  /// - 多个链接拼接的字符串（换行符分隔或简单拼接，如 magnet:...magnet:... 或 https://...https://...）
  ///
  /// 使用正则匹配所有链接开头，按位置切割出独立链接
  List<String> _flattenLinkSources(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return [];

    // 正则匹配 magnet: / http:// / https:// 的起始位置
    final linkPattern = RegExp(
      r'(magnet:|http://|https://)',
      caseSensitive: false,
    );
    final matches = linkPattern.allMatches(trimmed).toList();
    if (matches.isEmpty) return [];

    final result = <String>[];
    for (int i = 0; i < matches.length; i++) {
      final start = matches[i].start;
      final end = (i + 1 < matches.length)
          ? matches[i + 1].start
          : trimmed.length;
      final link = trimmed.substring(start, end).trim();
      if (link.isNotEmpty) {
        result.add(link);
      }
    }

    return result;
  }

  /// 添加文件任务
  Future<Set<String>> addFileTask(
    List<String> filePaths,
    String savePath,
  ) async {
    // 过滤出 torrent 文件
    final torrentFiles = filePaths
        .where((p) => p.toLowerCase().endsWith('.torrent'))
        .toList();
    if (torrentFiles.isEmpty) return {};

    final handler = _handlers[DownloadTaskType.torrent];
    if (handler == null) return {};

    return await handler.createTasks(
      torrentFiles,
      savePath,
      trackers: trackers,
    );
  }

  /// 暂停任务
  Future<void> pauseTask(DownloadTask task) async {
    final handler = _handlers[task.taskType];
    if (handler != null) {
      await handler.pauseTask(task);
    }
  }

  /// 继续任务（加入队列，等待下载调度）
  /// [trackers] 可选的额外 tracker URL 列表（仅 Torrent 类型支持）
  Future<void> resumeTask(DownloadTask task, {List<String>? trackers}) async {
    final handler = _handlers[task.taskType];
    if (handler != null) {
      await handler.enqueueTask(task);
    }
  }

  /// 删除任务
  Future<void> deleteTask(DownloadTask task, {bool deleteFiles = false}) async {
    final handler = _handlers[task.taskType];
    if (handler != null) {
      await handler.deleteTask(task, deleteFiles: deleteFiles);
    }
    if (task.infoHash != null) {
      taskManager.removeTask(task.infoHash!);
    }
  }

  /// 更新任务状态（通过 infoHash 查找，更新后自动通知 UI）
  void updateTaskStatus(String infoHash, Map<String, dynamic> status) {
    taskManager.updateTask(infoHash, (task) {
      final statusValue = status['taskStatus'];
      if (statusValue is TaskStatus) {
        task.taskStatus = statusValue;
      } else if (statusValue is int) {
        task.taskStatus = TaskStatus.fromValue(statusValue);
      }
      task.progress = status['progress'] as double? ?? task.progress;
      task.totalSize = status['totalSize'] as int? ?? task.totalSize;
      task.totalDone = status['totalDone'] as int? ?? task.totalDone;
      task.downloadRate = status['downloadRate'] as int? ?? task.downloadRate;
      task.uploadRate = status['uploadRate'] as int? ?? task.uploadRate;
    });
  }

  /// 根据 infoHash 查找任务（O(1) 查找）
  DownloadTask? findTaskByInfoHash(String infoHash) {
    return taskManager[infoHash];
  }

  /// 获取指定类型的任务列表
  List<DownloadTask> getTasksByType(int taskType) {
    return taskManager.getTasksByType(taskType);
  }

  /// 替换任务（用于更新任务实例）
  void replaceTask(DownloadTask oldTask, DownloadTask newTask) {
    taskManager.replaceTask(newTask);
  }
}
