import 'dart:convert';
import 'dart:io';

import 'package:download_app/download_task.dart';
import 'package:download_app/log_manager.dart';
import 'package:download_app/settings_manager.dart';
import 'package:download_app/task_manager.dart';
import 'package:download_app/task_status.dart';
import 'package:download_app/utils/format_util.dart';
import 'package:path/path.dart' as p;

import '../components/task_file_info.dart';
import 'download_wrapper_binding.dart';

/// 统一任务处理器
///
/// 合并原 HttpTaskHandler 与 MagnetTaskHandler 的职责：
/// wrapper 已完成 HTTP/BT 协议适配，app 侧不再按协议区分处理器。
/// 本类直接对接 wrapper FFI 绑定，提供添加/暂停/恢复/删除操作，
/// 以及 BT 特有的种子文件解析与文件清单查询。
class DownloadTaskHandler {
  static DownloadTaskHandler? _instance;

  static DownloadTaskHandler get instance =>
      _instance ??= DownloadTaskHandler._();

  DownloadTaskHandler._();

  // ========== 生命周期 ==========

  /// 初始化处理器：加载 FFI 库
  void initialize() {
    DownloadWrapperBinding.initialize();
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

  /// 添加链接任务（HTTP 或磁力链接）
  ///
  /// 按链接前缀自动区分协议：http(s):// 走 HTTP 通道，magnet: 走 BT 通道。
  /// wrapper 内部解析文件名，任务列表由回调驱动更新。
  Future<Set<String>> addLinkTasks(List<String> links) async {
    final created = <String>{};
    for (final link in links) {
      if (link.trim().isEmpty) continue;
      final isMagnet = link.trimLeft().toLowerCase().startsWith('magnet:');
      if (isMagnet) {
        final infoHash = DownloadWrapperBinding.parseMagnet(link);
        if (infoHash == null || infoHash.isEmpty) {
          LogManager.instance.e('解析磁力链接失败: $link');
          continue;
        }
        final result = DownloadWrapperBinding.addTorrentTask(
          infoHash: infoHash,
          magnetLink: link,
        );
        if (result.code != DwReason.none) {
          LogManager.instance.e('添加磁力任务失败: $link, ${result.message}');
          continue;
        }
        LogManager.instance.i('添加磁力任务: $link');
        created.add(infoHash);
      } else {
        final result = DownloadWrapperBinding.addTask(url: link);
        if (result.code != DwReason.none) {
          LogManager.instance.e('添加 HTTP 任务失败: $link, ${result.message}');
          continue;
        }
        LogManager.instance.i('添加 HTTP 任务: $link');
        created.add(link);
      }
    }
    return created;
  }

  /// 添加种子文件任务
  ///
  /// 调用方已通过 [prepareTorrentFile] 预解析获得 infoHash，
  /// 并通过文件选择对话框获得 fileIndexes（为空表示全选）。
  Future<String?> addTorrentFiles({
    required String infoHash,
    required String torrentFile,
    List<int>? fileIndexes,
  }) async {
    final result = DownloadWrapperBinding.addTorrentTask(
      infoHash: infoHash,
      torrentFile: torrentFile,
      fileIndexes: fileIndexes,
    );
    if (result.code != DwReason.none) {
      LogManager.instance.e('添加 Torrent 任务失败: $infoHash, ${result.message}');
      return null;
    }
    LogManager.instance.i('添加 Torrent 任务: $infoHash');
    return infoHash;
  }

  // ========== 暂停 / 恢复 / 删除（协议无关，直接调 wrapper API） ==========

  /// 暂停任务；成功返回 null，失败返回错误信息
  Future<String?> pauseTask(DownloadTask task) async {
    if (_isLocalEntry(task)) return null;
    final key = task.key;
    if (key == null) return null;
    if (task.taskStatus == TaskStatus.completed) return null;

    final result = DownloadWrapperBinding.pauseTask(key);
    if (result.code == DwReason.none) {
      task.taskStatus = TaskStatus.paused;
      LogManager.instance.i('暂停任务: ${task.displayName}');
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

    final result = DownloadWrapperBinding.resumeTask(key);
    if (result.code == DwReason.none) {
      LogManager.instance.i('恢复任务: ${task.displayName}');
      return null;
    }
    final msg = '恢复任务失败: ${result.message}';
    LogManager.instance.e(msg);
    return msg;
  }

  /// 删除任务
  Future<void> deleteTask(DownloadTask task, {bool deleteFiles = false}) async {
    final key = task.key;
    if (key == null) return;

    DownloadWrapperBinding.deleteTask(key, deleteFiles: deleteFiles);
    // 不直接移除：wrapper maintenance_loop 推送 is_delete 标识驱动
    LogManager.instance.i(
      deleteFiles
          ? '删除任务及文件: ${task.displayName}'
          : '删除任务: ${task.displayName}',
    );
  }

  // ========== BT 特有方法 ==========

  /// 预解析种子文件（不添加任务）：存在校验 → dw_parse_torrent_file
  ///
  /// 返回 info_hash 与文件清单，调用方直接传给文件选择对话框。
  Future<({String infoHash, List<DwFileInfoData> files})?> prepareTorrentFile(
    String path,
  ) async {
    final file = File(path);
    if (!await file.exists()) {
      LogManager.instance.e('Torrent 文件不存在: $path');
      return null;
    }
    final parsed = DownloadWrapperBinding.parseTorrentFile(path);
    if (parsed == null) {
      LogManager.instance.e('解析种子文件失败: $path');
      return null;
    }
    return parsed;
  }

  /// DwFileInfoData 列表 → 文件选择对话框所需的 Map 列表
  static List<Map<String, dynamic>> filesToDialogMaps(
    List<DwFileInfoData> files,
  ) {
    return files
        .map(
          (f) => {
            'index': f.index,
            'path': f.name,
            'size': f.size,
            'sizeFormatted': FormatUtil.size(f.size),
          },
        )
        .toList();
  }

  /// 获取任务下钻文件列表（磁盘扫描）
  ///
  /// 数据源为落盘目录（effectiveDir）真实文件树。
  Future<List<TaskFileInfo>> getFileListWithFallback(DownloadTask task) async {
    final dir = Directory(task.effectiveDir);
    if (!dir.existsSync()) return [];

    final diskFiles = dir.listSync(recursive: true).whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    return diskFiles.map((f) {
      final rel = p.relative(f.path, from: dir.path);
      int size = 0;
      try {
        size = f.lengthSync();
      } catch (_) {
        // 文件在扫描间隙被删除，大小置 0 交由状态判定兜底
      }
      return TaskFileInfo.fromDisk(
        task,
        relPath: rel,
        fullPath: f.path,
        size: size,
      );
    }).toList();
  }

  // ========== 任务加载与回调 ==========

  /// 获取所有任务（按创建时间倒序）
  List<DownloadTask> get tasks => TaskManager.instance.tasks;

  /// 加载库内任务快照并注册进度回调
  Future<void> loadTasks() async {
    await _loadTasksFromSnapshot();
    DownloadWrapperBinding.setProgressCallback(_onProgressUpdate);
  }

  /// 扫描本地文件：校验既有记录存在性 + 增量发现新文件/目录
  Future<void> scanLocalFile() async {
    final catalogPath = SettingsManager.instance.effectiveDownloadPath;
    if (catalogPath.isEmpty) return;
    try {
      DownloadWrapperBinding.scanLocalFile([catalogPath]);
      await _loadTasksFromSnapshot();
    } catch (e) {
      LogManager.instance.e('本地文件扫描失败: $e');
    }
  }

  /// 从库内一次性拉取任务快照填充 TaskManager
  Future<void> _loadTasksFromSnapshot() async {
    final snapshots = DownloadWrapperBinding.listTasks();
    final taskList = snapshots
        .map(_buildTaskFromSnapshot)
        .whereType<DownloadTask>()
        .toList();
    TaskManager.instance.loadAll(taskList);
  }

  /// 根据 wrapper 记录构造任务实例
  DownloadTask? _buildTaskFromSnapshot(DwFileRecordData s) {
    final identity = s.taskNaturalKey.isNotEmpty
        ? s.taskNaturalKey
        : s.rootName;
    if (identity.isEmpty) return null;

    final createTime = DateTime.fromMillisecondsSinceEpoch(
      s.createdAtMs > 0 ? s.createdAtMs : DateTime.now().millisecondsSinceEpoch,
    );
    final name = s.name.isNotEmpty ? s.name : identity;

    return DownloadTask(
      key: s.key,
      name: name,
      savePath: s.savePath,
      filename: s.filename,
      rootName: s.rootName,
      createTime: createTime,
      taskStatus: s.status,
      progress: s.progress,
      totalSize: s.totalSize,
      totalDone: s.totalDone,
      downloadRate: s.downloadRate,
      uploadRate: s.uploadRate,
    );
  }

  /// 处理 wrapper 推送的单条进度记录（回调驱动）
  void _onProgressUpdate(String json) {
    final Map<String, dynamic> record;
    try {
      record = jsonDecode(json) as Map<String, dynamic>;
    } catch (e) {
      LogManager.instance.e('进度回调 JSON 解析失败: $e');
      return;
    }
    final s = DwFileRecordData.fromJson(record);
    if (s.isDelete) {
      TaskManager.instance.removeTask(s.key);
      return;
    }
    final task = TaskManager.instance[s.key];
    if (task == null) return;
    _applyRecordFields(task, s);
  }

  /// 就地更新任务展示字段（批量更新，仅触发一次任务级通知）
  void _applyRecordFields(DownloadTask task, DwFileRecordData s) {
    task.applyUpdate((t) {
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
      final filename = s.filename;
      if (filename != null && filename.isNotEmpty && t.filename != filename) {
        t.filename = filename;
      }
      if (s.rootName.isNotEmpty && t.rootName != s.rootName) {
        t.rootName = s.rootName;
      }
      if (s.originalRootName.isNotEmpty &&
          t.originalRootName != s.originalRootName) {
        t.originalRootName = s.originalRootName;
      }
    });
  }

  // ========== 工具方法 ==========

  /// 是否为本地文件条目（无引擎对应，不参与暂停 / 恢复调度）
  bool _isLocalEntry(DownloadTask task) => task.key?.keyType == kKeyTypeLocal;
}
