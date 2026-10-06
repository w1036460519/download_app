import 'dart:convert';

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

  /// 加载库内任务快照（需要在 handler 初始化、dw_init 完成后调用），
  /// 并注册进度回调（后续增量更新由回调驱动）。
  Future<void> loadTasks() async {
    await _loadTasksFromSnapshot();
    // 注册进度回调：wrapper maintenance_loop 周期性推送脏记录 JSON
    DownloadWrapperBinding.setProgressCallback(_onProgressUpdate);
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
        LogManager.instance.e('处理器初始化失败（type=${handler.taskType}）: $e');
      }
    }
  }

  /// 扫描本地文件：校验既有记录存在性 + 增量发现新文件/目录。
  ///
  /// 1. 校验全量记录存在性：物理文件不存在则删除/标记错误，经进度回调通知 App。
  /// 2. 扫描传入目录集合，将未登记的条目注册为本地文件条目。
  /// 3. 重新加载全量快照以同步状态。
  Future<void> scanLocalFile() async {
    final catalogPath = SettingsManager.instance.effectiveDownloadPath;
    if (catalogPath.isEmpty) return;
    try {
      DownloadWrapperBinding.scanLocalFile([catalogPath]);
      // 重新加载全量快照以同步新增/失效状态
      await _loadTasksFromSnapshot();
    } catch (e) {
      LogManager.instance.e('本地文件扫描失败: $e');
    }
  }

  /// 销毁
  void destroy() {
    DownloadWrapperBinding.setProgressCallback(null);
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
  /// 此处仅读取快照用于列表展示；后续靠引擎状态轮询增量更新。
  Future<void> _loadTasksFromSnapshot() async {
    final snapshots = DownloadWrapperBinding.listTasks();
    // dw_list_tasks 已按 created_at 倒序（最新在前）
    final taskList = snapshots
        .map(_buildTaskFromSnapshot)
        .whereType<DownloadTask>()
        .toList();
    taskManager.loadAll(taskList);
  }

  /// 根据库内任务记录构造对应协议的任务实例（仅展示字段）
  DownloadTask? _buildTaskFromSnapshot(DwFileRecordData s) {
    // 本地文件条目：无引擎对应，keyType=LOCAL，naturalKey=contentRoot
    if (s.protocol == kKeyTypeLocal) {
      final name = s.name.isNotEmpty ? s.name : s.contentRoot;
      if (name.isEmpty) return null;
      final createTime = DateTime.fromMillisecondsSinceEpoch(
        s.createdAtMs > 0
            ? s.createdAtMs
            : DateTime.now().millisecondsSinceEpoch,
      );
      return DownloadTask(
        key: s.key,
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
    final isBt = s.protocol == kKeyTypeBt;
    final identity = isBt ? s.infoHash : s.url;
    if (identity.isEmpty) return null;
    final createTime = DateTime.fromMillisecondsSinceEpoch(
      s.createdAtMs > 0 ? s.createdAtMs : DateTime.now().millisecondsSinceEpoch,
    );
    final name = s.name.isNotEmpty ? s.name : identity;

    if (isBt) {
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

  /// 处理 wrapper 推送的单条进度记录（回调驱动）。
  ///
  /// wrapper maintenance_loop 将脏记录序列化为 FileRecord JSON 后通过
  /// dw_progress_cb 推送；此处在回调内立即深拷贝为 Dart 对象后处理。
  /// 回调在后台线程同步执行，仅做轻量内存操作 + notifyChanged。
  void _onProgressUpdate(String json) {
    final Map<String, dynamic> record;
    try {
      record = jsonDecode(json) as Map<String, dynamic>;
    } catch (e) {
      LogManager.instance.e('进度回调 JSON 解析失败: $e');
      return;
    }
    final s = DwFileRecordData.fromJson(record);
    // 删除标识：wrapper 已确认删除完成，从列表移除
    if (s.isDelete) {
      taskManager.removeTask(s.key);
      return;
    }
    final task = taskManager[s.key];
    if (task == null) {
      // 回调推送的新任务（初始快照未覆盖）：补建
      final built = _buildTaskFromSnapshot(s);
      if (built != null) {
        taskManager.addTask(built);
        taskManager.notifyChanged();
      }
      return;
    }
    if (_applyRecordFields(task, s)) {
      taskManager.notifyChanged();
    }
  }

  /// 就地更新任务展示字段，有实际变化时返回 true。
  bool _applyRecordFields(DownloadTask task, DwFileRecordData s) {
    var changed = false;
    if (task.taskStatus != s.status) {
      task.taskStatus = s.status;
      changed = true;
    }
    final progress = s.progress >= 0 ? s.progress : -1.0;
    if (task.progress != progress) {
      task.progress = progress;
      changed = true;
    }
    final totalSize = s.totalSize > 0 ? s.totalSize : -1;
    if (task.totalSize != totalSize) {
      task.totalSize = totalSize;
      changed = true;
    }
    final totalDone = s.totalDone >= 0 ? s.totalDone : -1;
    if (task.totalDone != totalDone) {
      task.totalDone = totalDone;
      changed = true;
    }
    final dlRate = s.downloadRate >= 0 ? s.downloadRate : -1;
    if (task.downloadRate != dlRate) {
      task.downloadRate = dlRate;
      changed = true;
    }
    final ulRate = s.uploadRate >= 0 ? s.uploadRate : -1;
    if (task.uploadRate != ulRate) {
      task.uploadRate = ulRate;
      changed = true;
    }
    final filename = s.filename;
    if (filename != null && filename.isNotEmpty && task.filename != filename) {
      task.filename = filename;
      changed = true;
    }
    if (s.contentRoot.isNotEmpty && task.contentRoot != s.contentRoot) {
      task.contentRoot = s.contentRoot;
      changed = true;
    }
    if (s.originalRootName.isNotEmpty &&
        task.originalRootName != s.originalRootName) {
      task.originalRootName = s.originalRootName;
      changed = true;
    }
    return changed;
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

      final result = await handler.createTasks(entry.value, savePath);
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

    return await handler.createTasks(torrentFiles, savePath);
  }

  /// 暂停任务
  Future<void> pauseTask(DownloadTask task) async {
    if (_isLocalEntry(task)) return;
    final handler = _handlers[task.taskType];
    if (handler != null) {
      await handler.pauseTask(task);
    }
  }

  /// 恢复任务（提交给库，由库内队列决定立即下载或排队）
  Future<void> resumeTask(DownloadTask task) async {
    if (_isLocalEntry(task)) return;
    final handler = _handlers[task.taskType];
    if (handler != null) {
      await handler.resumeTask(task);
    }
  }

  /// 是否为本地文件条目（无引擎对应，不参与暂停 / 恢复调度）
  bool _isLocalEntry(DownloadTask task) => task.key?.keyType == kKeyTypeLocal;

  /// 删除任务
  Future<void> deleteTask(DownloadTask task, {bool deleteFiles = false}) async {
    final key = task.key;
    final handler = _handlers[task.taskType];
    if (handler != null) {
      await handler.deleteTask(task, deleteFiles: deleteFiles);
    } else if (key != null) {
      // 无处理器的条目（如本地文件）：直接走任务级删除接口
      DownloadWrapperBinding.deleteTask(key, deleteFiles: deleteFiles);
      // 不直接移除：同样由 wrapper 推送 is_delete 标识驱动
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
