import 'download_task.dart';
import 'engine/http/download_wrapper_binding.dart';
import 'log_manager.dart';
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

  /// 加载库内任务快照（需要在 handler 初始化、dw_init 完成后调用）
  Future<void> loadTasks() async {
    await _loadTasksFromSnapshot();
  }

  /// 初始化所有处理器
  ///
  /// 各处理器独立 try/catch 保护：某个处理器（如依赖不同原生库的
  /// MagnetTaskHandler）初始化失败时不影响其他处理器与应用启动。
  Future<void> initializeHandlers() async {
    for (final handler in _handlers.values) {
      try {
        await handler.initialize();
      } catch (e) {
        LogManager.instance.e('[ERROR] 处理器初始化失败（type=${handler.taskType}）: $e');
      }
    }
  }

  /// 扫描本地文件并校验存在性（增量添加 + 失效标记）
  ///
  /// 1. 增量扫描 save_path 目录，新文件注册为本地任务（source=1，已完成态）
  /// 2. 校验既有本地任务的物理文件存在性，缺失则标记为 INVALIDATED
  /// 3. 重新加载全量快照以同步失效状态
  Future<void> scanAndValidateLocalTasks() async {
    final savePath = SettingsManager.instance.effectiveDownloadPath;
    if (savePath.isEmpty) return;
    try {
      // 增量扫描：仅新增，不删除旧记录
      final newSnapshots = DownloadWrapperBinding.scanLocalTasks(savePath);
      for (final s in newSnapshots) {
        final task = _buildTaskFromSnapshot(s);
        if (task != null) taskManager.addTask(task);
      }
      // 校验存在性：物理文件不存在则标记 INVALIDATED
      DownloadWrapperBinding.validateLocalTasks(savePath);
      // 重新加载全量快照以同步失效状态
      await _loadTasksFromSnapshot();
    } catch (e) {
      LogManager.instance.e('[ERROR] 本地任务扫描失败: $e');
    }
  }

  /// 销毁
  void destroy() {
    // 销毁所有处理器
    for (final handler in _handlers.values) {
      handler.destroy();
    }
    _handlers.clear();
    taskManager.clearTasks();
    _instance = null;
  }

  /// 从库内一次性拉取任务快照填充 TaskManager
  ///
  /// dw_init 已在库内重建注册表并重新调度 downloading/queued 任务，
  /// 此处仅读取快照用于列表展示；后续仅靠 dw_progress_cb 增量更新。
  Future<void> _loadTasksFromSnapshot() async {
    final snapshots = DownloadWrapperBinding.listTasks();
    // dw_list_tasks 已按 created_at 倒序（最新在前）
    final taskList = snapshots
        .map(_buildTaskFromSnapshot)
        .whereType<DownloadTask>()
        .toList();
    taskManager.loadAll(taskList);
  }

  /// 根据快照构造对应协议的任务实例（仅展示字段）
  DownloadTask? _buildTaskFromSnapshot(DwTaskSnapshotData s) {
    // 本地文件任务：识别键为文件名
    if (s.source == 1) {
      final name = s.name.isNotEmpty ? s.name : s.filename ?? '';
      if (name.isEmpty) return null;
      final createTime = DateTime.fromMillisecondsSinceEpoch(
        s.createdAtMs > 0
            ? s.createdAtMs
            : DateTime.now().millisecondsSinceEpoch,
      );
      // 本地文件任务：keyType=LOCAL，naturalKey=contentRoot
      final key = s.key.keyType == kKeyTypeLocal
          ? s.key
          : TaskKey.local(s.contentRoot.isNotEmpty ? s.contentRoot : name);
      return DownloadTask(
        key: key,
        name: name,
        taskType: DownloadTaskType.http,
        savePath: s.savePath,
        filename: s.filename,
        contentRoot: s.contentRoot,
        createTime: createTime,
        taskStatus: s.status,
        progress: s.progress,
        totalSize: s.totalSize,
        totalDone: s.totalDone,
        source: s.source,
      );
    }

    // 下载任务：按协议取识别键（BT 用 info_hash，HTTP 用 url）
    final key = s.protocol == 1 ? s.infoHash : s.url;
    if (key.isEmpty) return null;
    final createTime = DateTime.fromMillisecondsSinceEpoch(
      s.createdAtMs > 0 ? s.createdAtMs : DateTime.now().millisecondsSinceEpoch,
    );
    final name = s.name.isNotEmpty ? s.name : key;

    if (s.protocol == 1) {
      // BT/Torrent：来源类型无法从快照区分，统一按磁力链接处理
      return MagnetDownloadTask(
        key: TaskKey.bt(s.infoHash),
        name: name,
        savePath: s.savePath,
        sourceType: MagnetSourceType.link,
        filename: s.filename,
        contentRoot: s.contentRoot,
        infoHash: s.infoHash,
        createTime: createTime,
        taskStatus: s.status,
        progress: s.progress,
        totalSize: s.totalSize,
        totalDone: s.totalDone,
      );
    }

    // HTTP：识别键即 URL
    return HttpDownloadTask(
      key: TaskKey.http(s.url),
      name: name,
      url: s.url,
      savePath: s.savePath,
      filename: s.filename,
      contentRoot: s.contentRoot,
      infoHash: s.url,
      createTime: createTime,
      taskStatus: s.status,
      progress: s.progress,
      totalSize: s.totalSize,
      totalDone: s.totalDone,
    );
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

  /// 恢复任务（提交给库，由库内队列决定立即下载或排队）
  /// [trackers] 可选的额外 tracker URL 列表（仅 Torrent 类型支持）
  Future<void> resumeTask(DownloadTask task, {List<String>? trackers}) async {
    final handler = _handlers[task.taskType];
    if (handler != null) {
      await handler.resumeTask(task, trackers: trackers);
    }
  }

  /// 删除任务
  Future<void> deleteTask(DownloadTask task, {bool deleteFiles = false}) async {
    final handler = _handlers[task.taskType];
    if (handler != null) {
      await handler.deleteTask(task, deleteFiles: deleteFiles);
    }
    if (task.key != null) {
      taskManager.removeTask(task.key!);
    }
  }

  /// 更新任务状态（通过 naturalKey 查找，更新后自动通知 UI）
  void updateTaskStatus(String naturalKey, Map<String, dynamic> status) {
    taskManager.updateTaskById(naturalKey, (task) {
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

  /// 根据 naturalKey 查找任务（O(N) 扫描）
  DownloadTask? findById(String naturalKey) {
    return taskManager.byNaturalKey(naturalKey);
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
