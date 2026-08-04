import 'dart:io';

import 'package:download_app/download_task.dart';
import 'package:download_app/log_manager.dart';
import 'package:download_app/task_handler.dart';
import 'package:download_app/task_manager.dart';
import 'package:download_app/task_status.dart';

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

  /// 新建待选择文件的任务 id（add 成功后由页面取走，逐个弹出文件选择弹窗）
  final List<int> _pendingSelectionIds = [];

  /// 取走并清空待选择任务 id 列表
  List<int> takePendingSelectionIds() {
    final ids = List<int>.from(_pendingSelectionIds);
    _pendingSelectionIds.clear();
    return ids;
  }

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

    // 注册 BT 进度回调，接管原 alert 轮询的状态推送职责
    DownloadWrapperBinding.setTorrentProgressCallback(_onBtProgress);

    _initialized = true;
    LogManager.instance.i('Torrent 处理器初始化成功');
  }

  /// BT 进度回调处理
  ///
  /// 仅更新内存中的任务（UI 实时刷新），持久化由库内完成。
  void _onBtProgress(DwBtProgress p) {
    if (p.id == 0) return;
    final task = TaskManager.instance[p.id];
    if (task == null) return;

    task.taskStatus = p.status;
    task.progress = p.progress >= 0 ? p.progress : -1.0;
    task.totalSize = p.totalSize > 0 ? p.totalSize : -1;
    task.totalDone = p.totalDone >= 0 ? p.totalDone : -1;
    task.downloadRate = p.downloadRate >= 0 ? p.downloadRate : -1;
    task.uploadRate = p.uploadRate >= 0 ? p.uploadRate : -1;
    if (p.filename != null && p.filename!.isNotEmpty) {
      task.filename = p.filename;
    }
    // 重名包层目录名随定名事件产生（RESOLVING 判重后），进度帧携带即回填
    if (p.wrapDir != null && p.wrapDir!.isNotEmpty) {
      task.wrapDir = p.wrapDir;
    }

    TaskManager.instance.notifyChanged();
  }

  @override
  void destroy() {
    DownloadWrapperBinding.setTorrentProgressCallback(null);
    _initialized = false;
    _instance = null;
    LogManager.instance.i('Torrent 处理器已销毁');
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

      // 解析 info_hash 作为幂等键
      String? infoHash;
      if (isMagnet) {
        infoHash = DownloadWrapperBinding.magnetToInfoHash(source);
      } else {
        final file = File(source);
        if (!await file.exists()) {
          LogManager.instance.w('Torrent 文件不存在: $source');
          continue;
        }
        infoHash = DownloadWrapperBinding.torrentFileToInfoHash(source);
      }

      if (infoHash == null || infoHash.isEmpty) {
        LogManager.instance.w('无法解析 infoHash: $source');
        continue;
      }

      // 提交到库：库内幂等，已存在则返回既有 id
      // - 磁力链接需先获取元数据；torrent 文件需等待用户选择文件
      final result = DownloadWrapperBinding.addTorrentTask(
        magnetLink: isMagnet ? source : null,
        torrentFile: isMagnet ? null : source,
        savePath: savePath,
        trackers: trackers,
      );

      if (result.code != DwReason.none) {
        LogManager.instance.e('添加 Torrent 任务失败: $source, ${result.message}');
        continue;
      }

      final id = result.id;

      // 任务已存在（库幂等返回既有 id）：前移展示位置
      if (TaskManager.instance.contains(id)) {
        infoHashes.add(infoHash);
        TaskManager.instance.moveToFront(id);
        LogManager.instance.i('Torrent 任务已存在，前移: $infoHash');
        continue;
      }

      // 初始状态为 paused：库内 add 后仅入引擎解析元数据（metadata-only），
      // 不占调度名额；用户在文件选择弹窗确认后经 confirm_file_selection 转 queued。
      final task = MagnetDownloadTask(
        id: id,
        name: infoHash,
        sourceType: isMagnet ? MagnetSourceType.link : MagnetSourceType.file,
        magnetUri: isMagnet ? source : null,
        torrentPath: isMagnet ? null : source,
        savePath: savePath,
        infoHash: infoHash,
        taskStatus: TaskStatus.paused,
        createTime: DateTime.now(),
      );

      TaskManager.instance.addTask(task);
      _pendingSelectionIds.add(id);
      LogManager.instance.i(
        '添加 Torrent 任务: $infoHash (来源: ${isMagnet ? "磁力链接" : "种子文件"})',
      );
      infoHashes.add(infoHash);
    }

    return infoHashes;
  }

  @override
  Future<void> pauseTask(DownloadTask task) async {
    if (!DownloadTaskType.isTorrentBased(task.taskType)) return;
    if (task.id == null) return;
    if (task.taskStatus == TaskStatus.completed) return;

    final result = DownloadWrapperBinding.pauseTorrentTask(task.id!);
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
  Future<bool> resumeTask(DownloadTask task, {List<String>? trackers}) async {
    if (!DownloadTaskType.isTorrentBased(task.taskType)) return false;
    if (task.id == null) return false;

    // 续传由库内按 id 回读全字段还原，无需再传 magnetLink / savePath
    final result = DownloadWrapperBinding.resumeTorrentTask(task.id!);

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
    if (task.id == null) return;

    // 从库删除（库内同步删除持久化记录与 resume data；deleteFiles=true 时由
    // 库内待引擎释放资源后删除落盘文件，Dart 层不再直接操作磁盘）
    DownloadWrapperBinding.deleteTorrentTask(
      task.id!,
      deleteFiles: deleteFiles,
    );

    // 从 TaskManager 移除
    TaskManager.instance.removeTask(task.id!);

    LogManager.instance.i(
      deleteFiles
          ? '删除 Torrent 任务及文件: ${task.name}'
          : '删除 Torrent 任务: ${task.name}',
    );
  }

  // ========== Torrent Info ==========

  /// 从任务获取文件信息列表（供 UI 文件选择使用）
  ///
  /// 优先取库内已解析的文件列表；为空时（如尚未加入引擎的 torrent 文件）
  /// 回退到直接解析本地 .torrent 文件。
  Future<List<Map<String, dynamic>>> getTorrentInfo(DownloadTask task) async {
    if (task.id == null) return [];

    var files = DownloadWrapperBinding.getFileList(task.id!);

    if (files.isEmpty &&
        task is MagnetDownloadTask &&
        task.torrentPath != null) {
      final parsed = DownloadWrapperBinding.parseTorrentFile(task.torrentPath!);
      files = parsed.files;
    }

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

  /// 用户选择文件后确认下载
  ///
  /// 统一走库内 confirm_file_selection：落库文件选择并转入排队（跨重启有效），
  /// 空列表表示下载全部。任务经调度进入 RESOLVING 校验（元数据 + 定名）通过后
  /// 自动开下。不再直接操作引擎优先级 / resume，消除元数据未就绪时的时序冲突。
  ///
  /// [task] 任务对象
  /// [selectedIndexes] 选中的文件索引列表；空列表表示下载全部
  /// [totalFiles] 文件总数（保留签名兼容，库内按全量定型无需使用）
  Future<bool> startWithSelectedFiles(
    DownloadTask task,
    List<int> selectedIndexes,
    int totalFiles,
  ) async {
    if (task.id == null) return false;

    final result = DownloadWrapperBinding.confirmFileSelection(
      task.id!,
      selectedIndexes,
    );
    if (result.code != DwReason.none) {
      LogManager.instance.w('确认文件选择失败: ${task.name}, ${result.message}');
      return false;
    }

    // 乐观刷新：权威状态随后由进度回调对账。
    TaskManager.instance.notifyChanged();
    LogManager.instance.i(
      selectedIndexes.isEmpty
          ? '确认下载全部: ${task.name}'
          : '确认下载 ${selectedIndexes.length} 个文件: ${task.name}',
    );
    return true;
  }

  // ========== 文件列表 ==========

  /// 获取文件列表（优先引擎实时数据，回退数据库持久化）
  ///
  /// 文件树持久化由库内在元数据就绪时完成，app 侧只读不写
  /// （回写扁平列表会覆盖库内节点树）。
  /// 引擎 handle 存活时从实时接口获取；handle 已释放（任务完成/失败）时
  /// 从数据库读取持久化记录。
  Future<List<TaskFileInfo>> getFileListWithFallback(DownloadTask task) async {
    if (task.id == null) return [];

    List<DwFileInfoData> files;

    // 优先尝试引擎实时接口
    files = DownloadWrapperBinding.getFileList(task.id!);

    // 回退数据库（节点树含文件夹节点，统一在下方过滤）
    if (files.isEmpty) {
      files = DownloadWrapperBinding.loadTaskFiles(task.id!);
    }

    // 仍为空时尝试本地 .torrent 文件解析
    if (files.isEmpty &&
        task is MagnetDownloadTask &&
        task.torrentPath != null) {
      final parsed = DownloadWrapperBinding.parseTorrentFile(task.torrentPath!);
      files = parsed.files;
    }

    // 仅保留文件节点并附加物理状态判定
    return files
        .where((f) => f.isFile)
        .map((f) => TaskFileInfo.fromDwFile(task, f))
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
