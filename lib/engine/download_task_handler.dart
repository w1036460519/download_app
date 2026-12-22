import 'package:download_app/download_task.dart';
import 'package:download_app/log_manager.dart';
import 'package:download_app/settings_manager.dart';
import 'package:download_app/task_manager.dart';
import 'package:download_app/task_status.dart';

import 'download_engine_binding.dart';

/// 接收页面上的操作，把引擎返回的任务摘要同步到列表。
class DownloadTaskHandler {
  static DownloadTaskHandler? _instance;

  static DownloadTaskHandler get instance => _instance ??= DownloadTaskHandler._();

  DownloadTaskHandler._();

  /// 这里只检查原生入口。等工作目录和网络策略就绪后，首次下发配置才会启动服务。
  void initialize() {
    try {
      DownloadEngineBinding.initialize();
    } finally {
      final runtime = DownloadEngineBinding.runtime;
      if (runtime != null) LogManager.instance.i('[RUNTIME] $runtime');
    }
  }

  void destroy() {
    DownloadEngineBinding.destroy();
    TaskManager.instance.clearTasks();
    _instance = null;
  }

  /// 只返回引擎已接受的任务标识，供页面区分哪些链接还需重试。列表随任务事件更新。
  Future<Set<String>> addLinkTasks(List<String> links, {String? savePath}) async {
    final directory = savePath ?? SettingsManager.instance.effectiveDownloadPath;
    final Set<String> created = <String>{};
    for (final String link in links) {
      if (link.trim().isEmpty) continue;
      final result = await DownloadEngineBinding.addTask(url: link.trim(), savePath: directory);
      if (result.isSuccess) created.add(link);
    }
    return created;
  }

  /// 确认预览指纹与所选文件编号。原始种子仅在预览时读取，不复制或移动。
  Future<bool> addTorrentFiles({
    required String torrentFile,
    required TorrentPreview preview,
    List<int>? fileIndexes,
    String? savePath,
  }) async {
    final result = await DownloadEngineBinding.addTorrentTask(
      preview: preview,
      torrentFile: torrentFile,
      fileIndexes: fileIndexes,
      savePath: savePath ?? SettingsManager.instance.effectiveDownloadPath,
    );
    return result.isSuccess;
  }

  /// 暂停、恢复和删除成功时均返回 null，失败时将提示交给页面。
  Future<String?> pauseTask(DownloadTask task) async {
    if (_isLocalEntry(task)) return null;
    final key = task.key;
    if (key == null) return null;
    if (task.taskStatus == TaskStatus.completed) {
      return task.canShare ? '下载已完成，可在任务详情中停止分享' : '下载已完成';
    }

    final OperationResult result = await DownloadEngineBinding.pauseTask(key);
    return result.code == DwReason.none ? null : '暂停任务失败: ${result.message}';
  }

  Future<String?> resumeTask(DownloadTask task) async {
    if (_isLocalEntry(task)) return null;
    final key = task.key;
    if (key == null) return null;

    LogManager.instance.i('[任务控制] 请求继续 $key status=${task.taskStatus.name} bytes=${task.totalDone}');
    final OperationResult result = await DownloadEngineBinding.resumeTask(key);
    LogManager.instance.i('[任务控制] 继续请求返回 $key code=${result.code.name}');
    return result.code == DwReason.none ? null : '恢复任务失败: ${result.message}';
  }

  /// 恢复跟随全局设置只撤销本任务的手动停止，不继续下载或清除倍率限制。
  Future<String?> setSharingStopped(DownloadTask task, bool stopped) async {
    final key = task.key;
    if (key == null || !task.canShare || key.kernelId == null) return '此任务不支持分享';
    final result = await DownloadEngineBinding.setSharingStopped(key, stopped);
    if (result.isSuccess) return null;
    return result.message.isEmpty ? '任务分享设置未生效' : result.message;
  }

  /// 删除请求成功后，等引擎发来删除事件再移除列表项。
  Future<String?> deleteTask(DownloadTask task, {bool deleteFiles = false}) async {
    final key = task.key;
    if (key == null || _isLocalEntry(task)) return '此条目不支持删除任务';

    final OperationResult result = await DownloadEngineBinding.deleteTask(key, deleteFiles: deleteFiles);
    if (result.code == DwReason.none) return null;
    return result.message.isEmpty ? '删除任务失败' : result.message;
  }

  /// 文件索引沿用种子内的顺序，页面排序后仍用原索引提交选择。
  Future<TorrentPreview?> prepareTorrentFile(String path) async {
    final parsed = await DownloadEngineBinding.parseTorrentFile(path);
    return parsed.isSuccess ? parsed.data : null;
  }

  List<DownloadTask> get tasks => TaskManager.instance.tasks;

  Future<void> loadTasks() => DownloadEngineBinding.subscribeTasks(
    _onProgressUpdate,
    _reloadTasks,
    onRatesExpired: (key) => TaskManager.instance[key]?.expireRates(),
  );

  /// 用户主动刷新的快照与事件同步共用请求队列，避免旧响应覆盖新列表。
  Future<void> scanLocalFile() async {
    if (SettingsManager.instance.effectiveDownloadPath.isEmpty) return;
    try {
      _reloadTasks(await DownloadEngineBinding.listTasks());
    } catch (error) {
      LogManager.instance.e('[任务同步] 手动刷新失败 type=${error.runtimeType}');
    }
  }

  void _reloadTasks(List<TaskSnapshot> snapshots) {
    final manager = TaskManager.instance;
    // 详情页和多选状态都引用原任务对象。只复用内核中同一个实例。
    final tasks = <DownloadTask>[];
    final updates = <DownloadTask, TaskSnapshot>{};
    for (final s in snapshots) {
      if (s.isDelete || s.key.naturalKey.isEmpty) continue;
      final existing = manager[s.key];
      if (existing != null) {
        tasks.add(existing);
        updates[existing] = s;
      } else {
        tasks.add(_buildTaskFromSnapshot(s));
      }
    }
    // 先替换索引，再更新保留的对象，整张列表只刷新一次。
    final prepared = TaskManager.prepare(tasks);
    manager.install(prepared, replay: () => updates.forEach(_applyRecordFields));
    LogManager.instance.i('[任务同步] 全量加载完成 count=${prepared.tasks.length} reused=${updates.length}');
  }

  // 列表只保留摘要。文件清单、速率历史和分片在打开详情时读取。
  static DownloadTask _buildTaskFromSnapshot(TaskSnapshot s) {
    final createTime = DateTime.fromMillisecondsSinceEpoch(
      s.createdAtMs > 0 ? s.createdAtMs : DateTime.now().millisecondsSinceEpoch,
    );

    return DownloadTask(
      key: s.key,
      modifiedAtMs: s.modifiedAtMs,
      savePath: s.savePath,
      rootName: s.name,
      isDirectory: s.isDirectory,
      extension: s.extension,
      createTime: createTime,
      taskStatus: s.status,
      progress: s.progress,
      totalSize: s.totalSize,
      totalDone: s.totalDone,
      downloadRate: s.downloadRate,
      uploadRate: s.uploadRate,
      magnetLink: s.magnetLink,
      lastError: s.lastError,
      statusHint: s.statusHint,
      failureKind: s.failureKind,
      httpStatus: s.httpStatus,
    );
  }

  void _onProgressUpdate(TaskSnapshot s) {
    // 删除事件里没有进度和修改时间，只需要任务键。
    if (s.isDelete) {
      TaskManager.instance.removeTask(s.key);
      LogManager.instance.i('[任务同步] 已移除 ${s.key}');
      return;
    }
    if (const bool.fromEnvironment('DOWNLOAD_PROGRESS_TRACE')) {
      final int? lagMs = s.modifiedAtMs > 0 ? DateTime.now().millisecondsSinceEpoch - s.modifiedAtMs : null;
      LogManager.instance.i(
        '[任务同步] 收到进度 ${s.key} status=${s.status.name} '
        'modified_at=${s.modifiedAtMs} lag_ms=$lagMs bytes=${s.totalDone}/${s.totalSize}',
      );
    }
    if (s.key.naturalKey.isEmpty) return;
    var task = TaskManager.instance[s.key];
    // 全量加载期间发生的事件会重放，不能让较早的摘要覆盖已经显示的新进度。
    if (task != null && s.modifiedAtMs > 0 && s.modifiedAtMs < task.modifiedAtMs) return;
    final failed = s.status == TaskStatus.error;
    if (failed &&
        (task?.taskStatus != s.status ||
            task?.failureKind != s.failureKind ||
            task?.httpStatus != s.httpStatus ||
            task?.lastError != s.lastError)) {
      LogManager.instance.e(
        '[任务同步] 下载失败 ${s.key} kind=${s.failureKind} http=${s.httpStatus} bytes=${s.totalDone}/${s.totalSize}',
      );
    } else if (task?.taskStatus != s.status) {
      LogManager.instance.i(
        '[任务同步] ${s.key} ${task?.taskStatus.name ?? '新增'} → ${s.status.name} bytes=${s.totalDone}/${s.totalSize}',
      );
    }
    if (task == null) {
      task = _buildTaskFromSnapshot(s);
      TaskManager.instance.addTask(task);
      return;
    }
    _applyRecordFields(task, s);
  }

  // 一条摘要涉及多个展示字段，全部写完再通知对应行刷新。
  void _applyRecordFields(DownloadTask task, TaskSnapshot s) {
    task.applyUpdate((t) {
      t.lastError = s.lastError;
      t.statusHint = s.statusHint;
      t.failureKind = s.failureKind;
      t.httpStatus = s.httpStatus;
      if (s.magnetLink.isNotEmpty) t.magnetLink = s.magnetLink;
      t.savePath = s.savePath;
      t.modifiedAtMs = s.modifiedAtMs;
      if (t.taskStatus != s.status) t.taskStatus = s.status;
      final progress = s.progress >= 0 ? s.progress : -1.0;
      if (t.progress != progress) t.progress = progress;
      final totalSize = s.totalSize >= 0 ? s.totalSize : -1;
      if (t.totalSize != totalSize) t.totalSize = totalSize;
      final totalDone = s.totalDone >= 0 ? s.totalDone : -1;
      if (t.totalDone != totalDone) t.totalDone = totalDone;
      final dlRate = s.downloadRate >= 0 ? s.downloadRate : -1;
      if (t.downloadRate != dlRate) t.downloadRate = dlRate;
      final ulRate = s.uploadRate >= 0 ? s.uploadRate : -1;
      if (t.uploadRate != ulRate) t.uploadRate = ulRate;
      if (s.name.isNotEmpty && t.rootName != s.name) {
        t.rootName = s.name;
      }
      t.updateFileType(isDirectory: s.isDirectory, extension: s.extension);
    });
  }

  // 本地文件没有对应的下载任务，无法暂停、恢复或从下载队列中删除。
  bool _isLocalEntry(DownloadTask task) => task.key?.keyType == kKeyTypeLocal;
}
