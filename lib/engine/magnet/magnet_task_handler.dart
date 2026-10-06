import 'dart:io';

import 'package:download_app/download_task.dart';
import 'package:download_app/log_manager.dart';
import 'package:download_app/task_handler.dart';
import 'package:download_app/task_manager.dart';
import 'package:download_app/task_status.dart';
import 'package:path/path.dart' as p;

import '../http/download_wrapper_binding.dart';
import 'task_file_info.dart';

/// Torrent / Magnet 任务处理器
///
/// 基于 download_wrapper (libtorrent) 实现 BT 下载，使用 info_hash 作为任务
/// 唯一标识（幂等键），映射到 DownloadTask.infoHash 字段。
///
/// 持久化、断点续传与队列调度全部下沉到库内（dw_*）：本处理器仅负责
/// 提交（add/pause/resume/delete）与 BT 进度回调驱动内存态刷新，不触碰数据库。
class MagnetTaskHandler implements TaskHandler {
  static MagnetTaskHandler? _instance;

  static MagnetTaskHandler get instance => _instance ??= MagnetTaskHandler._();

  MagnetTaskHandler._();

  /// 是否已初始化
  bool _initialized = false;

  /// parse_torrent_file 解析缓存：infoHash → 文件清单
  ///
  /// 数据源为 dw_parse_torrent_file 响应的 data.files（JSON ABI）。
  /// 文件选择对话框直接消费；磁力链接任务元数据就绪前无清单来源，
  /// 由对话框轮询超时全选兑底。
  static final Map<String, List<DwFileInfoData>> _parsedFiles = {};

  @override
  int get taskType => DownloadTaskType.torrent;

  /// 同时处理 torrent 文件和 magnet 磁力链接
  @override
  Set<int> get taskTypes => {DownloadTaskType.torrent, DownloadTaskType.magnet};

  @override
  Future<void> initialize() async {
    if (_initialized) {
      LogManager.instance.i('Torrent 处理器已初始化，跳过');
      return;
    }

    // 确保 FFI 库已加载（dw_init 由 HTTP 处理器在其 initialize 中触发）
    DownloadWrapperBinding.initialize();

    // 引擎状态由 dw_progress_cb 回调驱动（DownloadManager._onProgressUpdate 接收端）：
    // 回调在后台线程同步执行，实现方立即 toDartString 深拷贝后处理。

    _initialized = true;
    LogManager.instance.i('Torrent 处理器初始化成功');
  }

  @override
  void destroy() {
    _initialized = false;
    _instance = null;
    LogManager.instance.i('Torrent 处理器已销毁');
  }

  @override
  Future<Set<String>> createTasks(List<String> sources, String savePath) async {
    if (!_initialized) return {};

    final infoHashes = <String>{};

    for (final source in sources) {
      final isMagnet = source.trimLeft().toLowerCase().startsWith('magnet:');

      // 解析 info_hash 作为幂等键（JSON ABI：统一响应 code/data）
      if (isMagnet) {
        final infoHash = DownloadWrapperBinding.parseMagnet(source);
        if (infoHash == null || infoHash.isEmpty) {
          LogManager.instance.w('解析磁力链接失败: $source');
          continue;
        }
        final hash = await _submitTorrentTask(
          infoHash: infoHash,
          magnetUri: source,
          savePath: savePath,
        );
        if (hash != null) infoHashes.add(hash);
      } else {
        // 种子文件：默认全选添加；需用户选择时走
        // prepareTorrentFile + submitTorrentTaskWithSelection（添加流程两步式）
        final parsed = await prepareTorrentFile(source);
        if (parsed == null) continue;
        final hash = await _submitTorrentTask(
          infoHash: parsed.infoHash,
          torrentFile: source,
          savePath: savePath,
        );
        if (hash != null) infoHashes.add(hash);
      }
    }

    return infoHashes;
  }

  /// 预解析种子文件（不添加任务）：存在校验 → dw_parse_torrent_file → 缓存清单
  ///
  /// 返回 info_hash 与文件清单，供文件选择对话框展示勾选；失败返回 null。
  Future<({String infoHash, List<DwFileInfoData> files})?> prepareTorrentFile(
    String path,
  ) async {
    if (!_initialized) return null;
    final file = File(path);
    if (!await file.exists()) {
      LogManager.instance.w('Torrent 文件不存在: $path');
      return null;
    }
    final parsed = DownloadWrapperBinding.parseTorrentFile(path);
    if (parsed == null) {
      LogManager.instance.w('解析种子文件失败: $path');
      return null;
    }
    // 缓存文件清单供文件选择对话框展示
    _parsedFiles[parsed.infoHash] = parsed.files;
    return parsed;
  }

  /// 携带文件选择提交种子任务（添加流程第二步，配合 [prepareTorrentFile]）
  ///
  /// [fileIndexes] 为 null 或空 = 下载全部文件；库内幂等，已存在则前移展示。
  /// 成功返回 info_hash，失败返回 null。
  Future<String?> submitTorrentTaskWithSelection({
    required String torrentFile,
    required String infoHash,
    required String savePath,
    List<int>? fileIndexes,
  }) async {
    if (!_initialized) return null;
    return _submitTorrentTask(
      infoHash: infoHash,
      torrentFile: torrentFile,
      savePath: savePath,
      fileIndexes: fileIndexes,
    );
  }

  /// 提交单个任务到库并注册进内存列表（createTasks 与选择提交共用的核心路径）
  ///
  /// [magnetUri] 与 [torrentFile] 二选一；[fileIndexes] 空 = 全选下载。
  /// 成功返回 info_hash，失败返回 null。
  Future<String?> _submitTorrentTask({
    required String infoHash,
    String? magnetUri,
    String? torrentFile,
    required String savePath,
    List<int>? fileIndexes,
  }) async {
    final isMagnet = magnetUri != null;
    final source = isMagnet ? magnetUri : (torrentFile ?? '');

    // tracker 已下沉为 session 级配置（见 setConfig），不再逐任务传递
    final result = DownloadWrapperBinding.addTorrentTask(
      infoHash: infoHash,
      magnetLink: magnetUri,
      torrentFile: torrentFile,
      savePath: savePath,
      fileIndexes: fileIndexes,
    );

    if (result.code != DwReason.none) {
      LogManager.instance.e('添加 Torrent 任务失败: $source, ${result.message}');
      return null;
    }

    // 库内回填的 TaskKey；BT 任务 naturalKey = info_hash
    final key = result.key ?? TaskKey.bt(infoHash);

    // 任务已存在（库幂等返回既有 key）：前移展示位置
    if (TaskManager.instance.contains(key)) {
      TaskManager.instance.moveToFront(key);
      LogManager.instance.i('Torrent 任务已存在，前移: $infoHash');
      return infoHash;
    }

    // 所有任务直接入队 QUEUED，引擎启动后自动开始
    final task = MagnetDownloadTask(
      key: key,
      name: infoHash,
      sourceType: isMagnet ? MagnetSourceType.link : MagnetSourceType.file,
      magnetUri: magnetUri,
      torrentPath: torrentFile,
      savePath: savePath,
      infoHash: infoHash,
      taskStatus: TaskStatus.queued,
      createTime: DateTime.now(),
    );

    TaskManager.instance.addTask(task);
    LogManager.instance.i(
      '添加 Torrent 任务: $infoHash (来源: ${isMagnet ? "磁力链接" : "种子文件"})',
    );
    return infoHash;
  }

  @override
  Future<void> pauseTask(DownloadTask task) async {
    if (!DownloadTaskType.isTorrentBased(task.taskType)) return;
    final key = task.key;
    if (key == null) return;
    if (task.taskStatus == TaskStatus.completed) return;

    final result = DownloadWrapperBinding.pauseTask(key);
    if (result.code == DwReason.none) {
      // 乐观更新内存态，库内进度回调随后做最终对账
      task.taskStatus = TaskStatus.paused;
      TaskManager.instance.notifyChanged();
      LogManager.instance.i('暂停 Torrent 任务: ${task.name}');
    } else {
      LogManager.instance.w('暂停 Torrent 任务失败: ${task.name}, ${result.message}');
    }
  }

  @override
  Future<bool> resumeTask(DownloadTask task) async {
    if (!DownloadTaskType.isTorrentBased(task.taskType)) return false;
    final key = task.key;
    if (key == null) return false;

    // 续传由库内按 key 回读全字段还原，无需再传 magnetLink / savePath
    final result = DownloadWrapperBinding.resumeTask(key);

    if (result.code == DwReason.none) {
      LogManager.instance.i('恢复 Torrent 任务: ${task.name}');
      return true;
    }
    LogManager.instance.w('恢复 Torrent 任务失败: ${task.name}, ${result.message}');
    return false;
  }

  @override
  Future<void> deleteTask(DownloadTask task, {bool deleteFiles = false}) async {
    if (!DownloadTaskType.isTorrentBased(task.taskType)) return;
    final key = task.key;
    if (key == null) return;

    // 从库删除（库内同步标记删除；deleteFiles=true 时由库内待引擎释放资源后
    // 删除落盘文件，Dart 层不再直接操作磁盘）
    DownloadWrapperBinding.deleteTask(key, deleteFiles: deleteFiles);

    // 不直接移除：wrapper maintenance_loop 会推送 is_delete 标识，
    // 前端 _onProgressUpdate 收到后从列表移除（事件驱动）。

    LogManager.instance.i(
      deleteFiles
          ? '删除 Torrent 任务及文件: ${task.name}'
          : '删除 Torrent 任务: ${task.name}',
    );
  }

  // ========== Torrent Info ==========

  /// 获取 torrent 文件清单（供文件选择对话框使用）
  ///
  /// 数据源为 createTasks 时 parse_torrent_file 的解析缓存；
  /// 磁力链接任务元数据就绪前无清单来源，返回空由对话框超时全选兑底。
  Future<List<Map<String, dynamic>>> getTorrentInfo(DownloadTask task) async {
    final hash = task.infoHash;
    if (hash == null || hash.isEmpty) return [];

    return filesToDialogMaps(_parsedFiles[hash] ?? const <DwFileInfoData>[]);
  }

  /// DwFileInfoData 列表 → 文件选择对话框所需的 Map 列表
  ///
  /// 'index' 为真实 torrent 文件索引（pad 过滤后可能不连续），对话框
  /// 确认时必须返回该索引而非列表位置。
  static List<Map<String, dynamic>> filesToDialogMaps(
    List<DwFileInfoData> files,
  ) {
    return files
        .map(
          (f) => {
            'index': f.index,
            'path': f.name,
            'size': f.size,
            'sizeFormatted': _formatBytes(f.size),
          },
        )
        .toList();
  }

  // ========== 文件列表 ==========

  /// 获取任务下钻文件列表（磁盘扫描）
  ///
  /// 产品语义：任务列表展示 FileRecord（一任务一行），下钻展示
  /// 物理路径中的文件。数据源为落盘目录（effectiveDir）真实文件树；
  /// parse 缓存中的元数据（index/offset）按相对路径对齐补充，
  /// 未命中时 index 置 -1（磁力任务无种子索引语义）。
  Future<List<TaskFileInfo>> getFileListWithFallback(DownloadTask task) async {
    final dir = Directory(task.effectiveDir);
    if (!dir.existsSync()) return [];

    final cached = _parsedFiles[task.infoHash];
    final diskFiles = dir.listSync(recursive: true).whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    return diskFiles.map((f) {
      final rel = p.relative(f.path, from: dir.path);
      DwFileInfoData? meta;
      if (cached != null) {
        for (final c in cached) {
          if (c.name == rel) {
            meta = c;
            break;
          }
        }
      }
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
        meta: meta,
      );
    }).toList();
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
