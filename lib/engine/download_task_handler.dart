import 'package:download_app/download_task.dart';
import 'package:download_app/log_manager.dart';
import 'package:download_app/settings_manager.dart';
import 'package:download_app/task_manager.dart';
import 'package:download_app/task_status.dart';

import 'download_wrapper_binding.dart';

/// 统一任务处理器
///
/// 合并原 HttpTaskHandler 与 MagnetTaskHandler 的职责：
/// wrapper 已完成 HTTP/BT 协议适配，app 侧不再按协议区分处理器。
/// 本类直接对接 wrapper FFI 绑定，提供添加/暂停/恢复/删除操作，
/// 以及 BT 特有的种子文件解析与文件清单查询。
class DownloadTaskHandler {
  static DownloadTaskHandler? _instance;

  static DownloadTaskHandler get instance => _instance ??= DownloadTaskHandler._();

  DownloadTaskHandler._();

  // ========== 生命周期 ==========

  /// 初始化处理器：加载 FFI 库
  void initialize() {
    try {
      DownloadWrapperBinding.initialize();
    } finally {
      final runtime = DownloadWrapperBinding.runtime;
      if (runtime != null) LogManager.instance.i('[RUNTIME] $runtime');
    }
    LogManager.instance.i('TaskHandler 初始化成功');
  }

  /// 销毁处理器
  void destroy() {
    DownloadWrapperBinding.setProgressCallback(null);
    DownloadWrapperBinding.destroy();
    TaskManager.instance.clearTasks();
    _instance = null;
    LogManager.instance.i('TaskHandler 已销毁');
  }

  // ========== 添加任务 ==========

  /// 按链接前缀自动区分协议：http(s):// 走 HTTP 通道，magnet: 走 BT 通道。
  /// wrapper 内部解析文件名，任务列表由回调驱动更新。
  Future<Set<String>> addLinkTasks(List<String> links, {String? savePath}) async {
    final directory = savePath ?? SettingsManager.instance.effectiveDownloadPath;
    final Set<String> created = <String>{};
    for (final String link in links) {
      if (link.trim().isEmpty) continue;
      final bool isMagnet = link.trimLeft().toLowerCase().startsWith('magnet:');
      if (isMagnet) {
        final parsed = await DownloadWrapperBinding.parseMagnet(link);
        final source = parsed.data;
        if (source == null || source.infoHash.isEmpty) {
          LogManager.instance.e('解析磁力链接失败: ${parsed.message}');
          continue;
        }
        final torrentPath = source.torrentPath;
        if (torrentPath != null) {
          if (!await addTorrentFiles(torrentFile: torrentPath, infoHash: source.infoHash, savePath: directory)) {
            continue;
          }
          LogManager.instance.i('磁力链接命中种子归档，已按种子文件添加: ${source.infoHash}');
        } else {
          final result = DownloadWrapperBinding.addTorrentTask(
            magnetLink: link,
            infoHash: source.infoHash,
            savePath: directory,
          );
          if (!result.isSuccess) {
            LogManager.instance.e('添加磁力任务失败: $link, ${result.message}');
            continue;
          }
          LogManager.instance.i('添加磁力任务: $link');
        }
        created.add(source.infoHash);
      } else {
        final result = DownloadWrapperBinding.addTask(url: link, savePath: directory);
        if (!result.isSuccess) {
          LogManager.instance.e('添加 HTTP 任务失败: $link, ${result.message}');
          continue;
        }
        LogManager.instance.i('添加 HTTP 任务: $link');
        created.add(link);
      }
    }
    return created;
  }

  /// 提交源路径和文件选择。种子转存由 Rust 添加流程完成。
  Future<bool> addTorrentFiles({
    required String torrentFile,
    required String infoHash,
    List<int>? fileIndexes,
    String? savePath,
  }) async {
    final result = DownloadWrapperBinding.addTorrentTask(
      infoHash: infoHash,
      torrentFile: torrentFile,
      fileIndexes: fileIndexes,
      savePath: savePath ?? SettingsManager.instance.effectiveDownloadPath,
    );
    if (!result.isSuccess) {
      LogManager.instance.e('添加 Torrent 任务失败: ${result.message}');
      return false;
    }
    return true;
  }

  // ========== 暂停 / 恢复 / 删除（协议无关，直接调 wrapper API） ==========

  /// 暂停任务；成功返回 null，失败返回错误信息
  Future<String?> pauseTask(DownloadTask task) async {
    if (_isLocalEntry(task)) return null;
    final key = task.key;
    if (key == null) return null;
    if (task.taskStatus == TaskStatus.completed) return null;

    final OperationResult result = DownloadWrapperBinding.pauseTask(key);
    if (result.code == DwReason.none) {
      LogManager.instance.i('暂停任务: ${task.name}');
      return null;
    }
    final msg = '暂停任务失败: ${result.message}';
    LogManager.instance.e(msg);
    return msg;
  }

  /// 恢复任务；成功返回 null，失败返回错误信息
  Future<String?> resumeTask(DownloadTask task) async {
    if (_isLocalEntry(task)) return null;
    final key = task.key;
    if (key == null) return null;

    final OperationResult result = DownloadWrapperBinding.resumeTask(key);
    if (result.code == DwReason.none) {
      LogManager.instance.i('恢复任务: ${task.name}');
      return null;
    }
    final msg = '恢复任务失败: ${result.message}';
    LogManager.instance.e(msg);
    return msg;
  }

  /// 删除任务；成功返回 null，失败返回错误信息。
  Future<String?> deleteTask(DownloadTask task, {bool deleteFiles = false}) async {
    final key = task.key;
    if (key == null || _isLocalEntry(task)) return '此条目不支持删除任务';

    final OperationResult result = DownloadWrapperBinding.deleteTask(key, deleteFiles: deleteFiles);
    if (result.code != DwReason.none) {
      final String message = result.message.isEmpty ? '删除任务失败' : result.message;
      LogManager.instance.e('删除任务失败: ${task.name} ${result.code.name} $message');
      return message;
    }
    LogManager.instance.i(deleteFiles ? '删除任务及文件: ${task.name}' : '删除任务: ${task.name}');
    return null;
  }

  // ========== BT 特有方法 ==========

  /// 预解析只传源路径，返回 infohash 和原始索引文件列表。
  Future<({String infoHash, String name, List<TaskFile> files})?> prepareTorrentFile(String path) async {
    final parsed = await DownloadWrapperBinding.parseTorrentFile(path);
    if (!parsed.isSuccess) {
      LogManager.instance.e('解析种子文件失败: ${parsed.message}');
      return null;
    }
    return parsed.data;
  }

  // ========== 任务加载与回调 ==========

  /// 获取所有任务（按创建时间倒序）
  List<DownloadTask> get tasks => TaskManager.instance.tasks;

  /// 先注册当前 isolate 的回调，避免读取快照后漏掉任务变化。
  Future<void> loadTasks() async {
    // 查询异步执行时，先缓存到达的变更，快照落地后按顺序补上，避免覆盖进度或恢复已删除的任务。
    List<TaskSnapshot>? pending = [];
    DownloadWrapperBinding.setProgressCallback((task) {
      final queue = pending;
      if (queue != null) {
        queue.add(task);
      } else {
        _onProgressUpdate(task);
      }
    });
    try {
      final prepared = _prepareTasks(await DownloadWrapperBinding.loadInitialTasks());
      TaskManager.instance.install(
        prepared,
        replay: () {
          for (final task in pending!) {
            _onProgressUpdate(task);
          }
          pending = null;
        },
      );
    } catch (_) {
      DownloadWrapperBinding.setProgressCallback(null);
      rethrow;
    }
  }

  /// 刷新下载快照。物理文件列表通过 get_files 独立读取。
  Future<void> scanLocalFile() async {
    final catalogPath = SettingsManager.instance.effectiveDownloadPath;
    if (catalogPath.isEmpty) return;
    try {
      TaskManager.instance.install(_prepareTasks(DownloadWrapperBinding.listTasks()));
    } catch (e) {
      LogManager.instance.e('本地文件扫描失败: $e');
    }
  }

  static PreparedTasks _prepareTasks(List<TaskSnapshot> snapshots) =>
      TaskManager.prepare(snapshots.map(_buildTaskFromSnapshot).whereType<DownloadTask>());

  /// 根据 wrapper 记录构造任务实例
  static DownloadTask? _buildTaskFromSnapshot(TaskSnapshot s) {
    if (s.key.naturalKey.isEmpty) return null;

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
    );
  }

  /// 处理 wrapper 推送的单条进度记录（回调驱动）
  void _onProgressUpdate(TaskSnapshot s) {
    if (const bool.fromEnvironment('DOWNLOAD_PROGRESS_TRACE')) {
      final int? lagMs = s.modifiedAtMs > 0 ? DateTime.now().millisecondsSinceEpoch - s.modifiedAtMs : null;
      LogManager.instance.i(
        '[回调] 收到进度 task=${s.key.naturalKey} status=${s.status.name} '
        'modified_at=${s.modifiedAtMs} lag_ms=$lagMs bytes=${s.totalDone}/${s.totalSize}',
      );
    }
    if (s.isDelete) {
      TaskManager.instance.removeTask(s.key);
      return;
    }
    var task = TaskManager.instance[s.key];
    if (task != null && s.modifiedAtMs > 0 && s.modifiedAtMs < task.modifiedAtMs) return;
    final previous = task?.latestSnapshot;
    if ((s.status == TaskStatus.error || s.status == TaskStatus.fail) &&
        s.lastError.isNotEmpty &&
        (previous?.status != s.status || previous?.lastError != s.lastError)) {
      LogManager.instance.e('[回调] 下载失败 task=${s.key.naturalKey} bytes=${s.totalDone} error=${s.lastError}');
    }
    if (task == null) {
      // 任务不在列表中（首次回调到达），从记录构造并添加
      task = _buildTaskFromSnapshot(s);
      if (task == null) return;
      TaskManager.instance.addTask(task);
      LogManager.instance.i('[回调] 补建任务: ${task.name}');
      return;
    }
    if (task.taskStatus != s.status) {
      LogManager.instance.i('[回调] 任务状态 ${task.taskStatus.name} → ${s.status.name} task=${s.key.naturalKey}');
    }
    _applyRecordFields(task, s);
  }

  /// 就地更新任务展示字段（批量更新，仅触发一次任务级通知）
  void _applyRecordFields(DownloadTask task, TaskSnapshot s) {
    task.applyUpdate((t) {
      t.latestSnapshot = s;
      t.savePath = s.savePath;
      t.modifiedAtMs = s.modifiedAtMs;
      if (t.taskStatus != s.status) t.taskStatus = s.status;
      final progress = s.progress >= 0 ? s.progress : -1.0;
      if (t.progress != progress) t.progress = progress;
      final totalSize = s.totalSize > 0 ? s.totalSize : -1;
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

  // ========== 工具方法 ==========

  /// 是否为本地文件条目（无引擎对应，不参与暂停 / 恢复调度）
  bool _isLocalEntry(DownloadTask task) => task.key?.keyType == kKeyTypeLocal;
}
