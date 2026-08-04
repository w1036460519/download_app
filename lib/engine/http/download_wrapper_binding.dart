import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'package:download_app/task_status.dart';
import 'http_download_task.dart';

// 通用枚举（TaskStatus / DwReason / DwLogLevel）已统一迁移至 task_status.dart，
// 与 download_wrapper 的 dw_* C ABI 枚举一一对应。

// HTTP 协议标识（对应 dw_protocol_t.DW_PROTOCOL_HTTP）
const int _kProtocolHttp = 0;

// BT/Torrent 协议标识（对应 dw_protocol_t.DW_PROTOCOL_TORRENT）
const int _kProtocolTorrent = 1;

// ========== 结构体定义（与 download_wrapper.h 一一对应） ==========

/// 进度 / 状态推送 payload（对应 dw_progress_t）
///
/// 字段顺序、类型必须与 C 结构体严格一致：
/// 通用字段 → HTTP 特有 → BT 特有。
base class DwProgress extends Struct {
  // ===== 通用字段 =====
  external Pointer<Utf8> url; // HTTP 识别键与展示；BT 为空串
  external Pointer<Utf8> infoHash; // BT 识别键与展示；HTTP 为空串

  @Int32()
  external int protocol; // dw_protocol_t

  external Pointer<Utf8> name;
  external Pointer<Utf8> outputPath;
  external Pointer<Utf8> filename;

  @Int64()
  external int totalSize;

  @Int64()
  external int totalDone;

  @Int64()
  external int remaining;

  @Double()
  external double progress;

  @Double()
  external double downloadRate;

  @Double()
  external double eta;

  @Int32()
  external int taskStatus; // dw_task_status_t

  @Int32()
  external int reason; // dw_reason_t

  external Pointer<Utf8> message;

  @Int64()
  external int savedAtUnixMs;

  // ===== HTTP 特有字段 =====
  @Int32()
  external int supportRange;

  external Pointer<Utf8> etag;
  external Pointer<Utf8> lastModified;

  // ===== BT 特有字段 =====
  @Double()
  external double uploadRate;

  // ===== 交互主键（追加，与 C 端 dw_progress_t 末尾对齐） =====
  // 任务自增 id：上层交互主键，由库内回填；url / info_hash 保留为引擎标识与展示数据。
  @Int64()
  external int id;

  // ===== 重名包层（追加，与 C 端 dw_progress_t 末尾对齐） =====
  // 重名包层目录名（原名(n)）；未冲突为空串。物理路径 = outputPath/wrapDir/filename。
  external Pointer<Utf8> wrapDir;
}

/// 添加 / 恢复任务参数（对应 dw_task_params_t）
base class DwTaskParams extends Struct {
  // ===== 通用字段 =====
  external Pointer<Utf8> savePath;
  external Pointer<Utf8> filename;

  external Pointer<Uint8> resumeData;

  @IntPtr()
  external int resumeDataSize;

  // ===== HTTP 特有 =====
  external Pointer<Utf8> url;
  external Pointer<Utf8> traceId;

  // ===== BT 特有 =====
  external Pointer<Utf8> infoHash;
  external Pointer<Utf8> magnetLink;
  external Pointer<Utf8> torrentFile;
  external Pointer<Pointer<Utf8>> trackers;

  @Int32()
  external int trackerCount;

  external Pointer<Int32> fileIndexes;

  @Int32()
  external int fileIndexSize;

  external Pointer<Pointer<Utf8>> urlSeeds;

  @Int32()
  external int urlSeedCount;

  // ===== 队列（通用，追加保持 ABI 兼容） =====
  // 队列优先级：越大越优先，默认 0；同级按提交顺序 FIFO。
  @Int32()
  external int priority;
}

/// 同步返回结果（对应 dw_submit_result_t）
base class DwSubmitResult extends Struct {
  @Int32()
  external int code;

  external Pointer<Utf8> message;

  // 任务自增 id：add 成功回填新建 id，控制操作回显入参 id。
  @Int64()
  external int id;
}

/// 任务列表快照（对应 dw_task_snapshot_t）
///
/// 由 dw_list_tasks 返回，用于启动时一次性还原任务列表。
/// 字段顺序、类型必须与 C 结构体严格一致。
base class DwTaskSnapshot extends Struct {
  external Pointer<Utf8> url; // HTTP 识别键与展示；BT 为空串
  external Pointer<Utf8> infoHash; // BT 识别键与展示；HTTP 为空串

  @Int32()
  external int protocol; // dw_protocol_t

  external Pointer<Utf8> name;
  external Pointer<Utf8> savePath;
  external Pointer<Utf8> filename;

  @Int32()
  external int status; // dw_task_status_t

  @Double()
  external double progress;

  @Int64()
  external int totalSize;

  @Int64()
  external int totalDone;

  @Int32()
  external int priority;

  @Int64()
  external int createdAt; // Unix 毫秒

  // 任务自增 id（上层交互主键），与 C 端 dw_task_snapshot_t 末尾对齐。
  @Int64()
  external int id;

  // 重名包层目录名（原名(n)）；未冲突为空串。物理路径 = savePath/wrapDir/name。
  external Pointer<Utf8> wrapDir;
}

/// 任务快照数据（Dart 侧值对象，与 native 内存解耦）
///
/// 从 [DwTaskSnapshot] 深拷贝而来，调用方无需关心 native 生命周期。
class DwTaskSnapshotData {
  final int id;
  final String url; // HTTP 识别键；BT 为空串
  final String infoHash; // BT 识别键；HTTP 为空串
  final int protocol;
  final String name;
  final String savePath;
  final String? filename;
  final String? wrapDir; // 重名包层目录名；未冲突为 null，有效目录 = savePath/wrapDir
  final TaskStatus status;
  final double progress;
  final int totalSize;
  final int totalDone;
  final int priority;
  final int createdAtMs;

  const DwTaskSnapshotData({
    required this.id,
    required this.url,
    required this.infoHash,
    required this.protocol,
    required this.name,
    required this.savePath,
    required this.filename,
    required this.wrapDir,
    required this.status,
    required this.progress,
    required this.totalSize,
    required this.totalDone,
    required this.priority,
    required this.createdAtMs,
  });
}

/// BT 文件信息（对应 dw_file_info_t）
///
/// 字段顺序与 C 端 dw_file_info_t 严格一致：Dart FFI 按本结构大小
/// 计算数组步进，任何字段缺失都会导致多元素数组读取错位。
base class DwFileInfo extends Struct {
  @Int32()
  external int index;

  external Pointer<Utf8> name;

  @Int64()
  external int size;

  @Int64()
  external int nodeId;

  @Int64()
  external int parentId;

  @Int32()
  external int type;

  external Pointer<Utf8> prefix;

  external Pointer<Utf8> ext;

  @Int32()
  external int status;

  @Int64()
  external int createdAt;
}

/// BT 文件信息数据（Dart 侧值对象）
///
/// 两种来源共用：扁平列表（getFileList/parseTorrentFile，name 为完整
/// 相对路径，prefix 为空）与节点树（loadTaskFiles，name 为纯节点名，
/// prefix 为父路径累积）。物理相对路径统一取 [relPath]。
class DwFileInfoData {
  final int index;
  final String name;
  final int size;

  /// 节点类型：0=文件夹，1=文件（扁平列表恒为 1）
  final int type;

  /// 父路径累积（含尾部分隔符；扁平列表为空串）
  final String prefix;

  const DwFileInfoData({
    required this.index,
    required this.name,
    required this.size,
    this.type = 1,
    this.prefix = '',
  });

  /// 是否文件节点（过滤文件夹用）
  bool get isFile => type == 1;

  /// 保存目录下的相对路径（已含种子根目录段），拼接物理路径用
  String get relPath => '$prefix$name';
}

/// 文件内已下载字节区间（对应 dw_byte_range_t）
///
/// start / end 均为文件内偏移，end 含（闭区间）。
base class DwByteRange extends Struct {
  @Int64()
  external int start;

  @Int64()
  external int end;
}

/// 文件内已下载字节区间数据（Dart 侧值对象）
class DwByteRangeData {
  final int start; // 文件内起始字节（含）
  final int end; // 文件内结束字节（含）

  const DwByteRangeData({required this.start, required this.end});
}

/// BT 进度推送数据（从 dw_progress_t 的 BT 字段深拷贝）
///
/// 与 HTTP 共用同一回调，由 protocol 字段区分后分发。
class DwBtProgress {
  final int id;
  final String infoHash;
  final String name;
  final String? filename;
  final String savePath;
  final String? wrapDir; // 重名包层目录名；未冲突为 null，有效目录 = savePath/wrapDir
  final TaskStatus status;
  final double progress;
  final int totalSize;
  final int totalDone;
  final int downloadRate;
  final int uploadRate;

  const DwBtProgress({
    required this.id,
    required this.infoHash,
    required this.name,
    required this.filename,
    required this.savePath,
    required this.wrapDir,
    required this.status,
    required this.progress,
    required this.totalSize,
    required this.totalDone,
    required this.downloadRate,
    required this.uploadRate,
  });

  /// 从 C 端 dw_progress_t 构造（BT 协议识别键为 info_hash）
  factory DwBtProgress.fromStruct(DwProgress p) {
    final hash = p.infoHash.address != 0 ? p.infoHash.toDartString() : '';
    final wrap = p.wrapDir.address != 0 ? p.wrapDir.toDartString() : '';
    return DwBtProgress(
      id: p.id,
      infoHash: hash,
      name: p.name.address != 0 ? p.name.toDartString() : '',
      filename: p.filename.address != 0 ? p.filename.toDartString() : null,
      savePath: p.outputPath.address != 0 ? p.outputPath.toDartString() : '',
      wrapDir: wrap.isNotEmpty ? wrap : null,
      status: TaskStatus.fromValue(p.taskStatus),
      progress: p.progress,
      totalSize: p.totalSize,
      totalDone: p.totalDone,
      downloadRate: p.downloadRate >= 0 ? p.downloadRate.toInt() : -1,
      uploadRate: p.uploadRate >= 0 ? p.uploadRate.toInt() : -1,
    );
  }
}

/// 下载器全局配置（对应 dw_config_t）
///
/// 布局：HTTP 配置 → BT 配置 → 通用配置。
base class DwConfig extends Struct {
  // ===== HTTP 配置 =====
  @Int32()
  external int connectTimeoutSeconds;

  @Int32()
  external int requestTimeoutSeconds;

  @Int32()
  external int lowSpeedLimitBps;

  @Int32()
  external int lowSpeedTime;

  @Int32()
  external int maxRedirect;

  external Pointer<Utf8> proxy;
  external Pointer<Utf8> proxyUsername;
  external Pointer<Utf8> proxyPassword;
  external Pointer<Utf8> userAgent;

  @Int32()
  external int verifySsl;

  external Pointer<Utf8> caBundle;

  @Int32()
  external int maxRetries;

  @Int32()
  external int defaultParts;

  @Int64()
  external int minSizeForSplit;

  // ===== BT 配置 =====
  @Int32()
  external int listenPort;

  @Int32()
  external int maxConcurrentDownloads;

  @Int32()
  external int downloadRateLimit;

  @Int32()
  external int uploadRateLimit;

  // ===== 通用配置 =====
  @Int32()
  external int statusCallbackIntervalMs;

  @Int32()
  external int logLevel; // dw_log_level_t

  external Pointer<Utf8> workDir;

  // ===== 追加字段（置于末尾，与 C 端 dw_config_t 对齐） =====
  // BT 做种分享率上限：0=库内默认 3.0（下载:上传=1:3），<0=永久做种。
  @Double()
  external double seedRatioLimit;
}

// ========== 回调类型定义 ==========

/// 进度回调 Native 签名（对应 dw_progress_cb）
typedef DwProgressCallbackNative = Void Function(Pointer<DwProgress> progress);

/// 日志回调 Native 签名（对应 dw_log_cb）
///
/// 相比旧版新增 func / line 两个参数。
typedef DwLogCallbackNative =
    Void Function(
      Int32 level, // dw_log_level_t: 0=DEBUG 1=INFO 2=ERROR
      Pointer<Utf8> message,
      Pointer<Utf8> traceId,
      Pointer<Utf8> func,
      Int32 line,
      Int64 timestampUnixMs,
    );

// ========== FFI 绑定类 ==========

/// Download Wrapper FFI 绑定
///
/// 封装 download_wrapper 动态库的 dw_* C ABI，全局单例模式，无需持有句柄。
/// 本绑定当前仅服务 HTTP 协议（protocol = DW_PROTOCOL_HTTP）。
class DownloadWrapperBinding {
  static DynamicLibrary? _lib;

  /// 是否已调用过 dw_init
  static bool _inited = false;

  // ========== 函数指针 ==========

  static int Function(Pointer<DwConfig> cfg)? _dwInit;
  static void Function()? _dwDestroy;
  static int Function(Pointer<DwConfig> cfg)? _dwSetConfig;
  static void Function(bool allowed)? _dwSetNetworkAllowed;
  static void Function(Pointer<NativeFunction<DwProgressCallbackNative>> cb)?
  _dwSetProgressCallback;
  static void Function(Pointer<NativeFunction<DwLogCallbackNative>> cb)?
  _dwSetLogCallback;
  static int Function(
    int protocol,
    Pointer<DwTaskParams> params,
    Pointer<DwSubmitResult> outResult,
  )?
  _dwAddTask;
  static int Function(int protocol, int id, Pointer<DwSubmitResult> outResult)?
  _dwPauseTask;
  static int Function(
    int protocol,
    int id,
    int deleteFiles,
    Pointer<DwSubmitResult> outResult,
  )?
  _dwDeleteTask;
  static void Function(Pointer<DwSubmitResult> result)? _dwSubmitResultRelease;
  static int Function(
    Pointer<Pointer<DwTaskSnapshot>> outTasks,
    Pointer<Int32> outCount,
  )?
  _dwListTasks;
  static int Function(int id, int priority)? _dwSetTaskPriority;
  static void Function(Pointer<DwTaskSnapshot> tasks, int count)?
  _dwTaskListFree;

  // ----- BT 专用 -----
  static int Function(int protocol, int id, Pointer<DwSubmitResult> outResult)?
  _dwResumeTask;
  static Pointer<Utf8> Function(Pointer<Utf8> magnet)? _dwMagnetToInfoHash;
  static Pointer<Utf8> Function(Pointer<Utf8> path)? _dwTorrentFileToInfoHash;
  static Pointer<Utf8> Function(int id)? _dwInfoHashToMagnet;
  static int Function(int id, int fileIndex, int priority)? _dwSetFilePriority;
  static int Function(
    Pointer<Utf8> path,
    Pointer<Pointer<Utf8>> outHash,
    Pointer<Pointer<DwFileInfo>> outFiles,
    Pointer<Int32> outCount,
  )?
  _dwParseTorrentFile;
  static int Function(
    int id,
    Pointer<Pointer<DwFileInfo>> outFiles,
    Pointer<Int32> outCount,
  )?
  _dwGetFileList;
  static void Function(Pointer<DwFileInfo> files, int count)? _dwFileListFree;
  static void Function(Pointer<Void> ptr)? _dwFree;

  // ----- 任务文件持久化 -----
  static int Function(
    int id,
    Pointer<Pointer<DwFileInfo>> outFiles,
    Pointer<Int32> outCount,
  )?
  _dwLoadTaskFiles;

  // ----- 边下边播（播放区间 / 提优 / 批量优先级 / 播放进度） -----
  static int Function(
    int id,
    int fileIndex,
    Pointer<Pointer<DwByteRange>> outRanges,
    Pointer<Int32> outCount,
  )?
  _dwGetFileRanges;
  static void Function(Pointer<DwByteRange> ranges, int count)?
  _dwByteRangeFree;
  static int Function(
    int id,
    Pointer<Int32> fileIndexes,
    Pointer<Int32> priorities,
    int count,
    Pointer<DwSubmitResult> outResult,
  )?
  _dwSetFilePriorities;
  static int Function(
    int id,
    Pointer<Int32> fileIndexes,
    int count,
    Pointer<DwSubmitResult> outResult,
  )?
  _dwConfirmFileSelection;
  static int Function(
    int id,
    int fileIndex,
    int byteOffset,
    Pointer<DwSubmitResult> outResult,
  )?
  _dwSetPlayingFile;
  static int Function(
    int id,
    int fileIndex,
    int positionMs,
    Pointer<DwSubmitResult> outResult,
  )?
  _dwSetPlayPosition;
  static int Function(int id, int fileIndex, Pointer<Int64> outPositionMs)?
  _dwGetPlayPosition;

  // 进度回调 Dart 层缓存（按协议分发）
  static void Function(HttpDownloadTask progress)? _httpProgressCallback;
  static void Function(DwBtProgress progress)? _btProgressCallback;

  /// 初始化库
  ///
  /// 支持重复调用（库已加载时直接返回）。
  ///
  /// 平台对应库文件：
  /// - macOS / iOS  : `libdownload_wrapper.dylib`（放入 App Bundle Frameworks，
  ///   通过 @rpath 加载；失败时回退 `DynamicLibrary.process()`）
  /// - Android / Linux : `libdownload_wrapper.so`
  /// - Windows      : `download_wrapper.dll`
  static void initialize() {
    if (_lib != null) return;
    _lib = _loadLibrary();
    _bindFunctions();
  }

  /// 加载动态库（按平台解析库名与加载策略）
  static DynamicLibrary _loadLibrary() {
    if (Platform.isMacOS || Platform.isIOS) {
      // Actions 构建的 dylib 放入 Runner 的 Frameworks 目录后，
      // 可经 @rpath 通过库名加载；未放入时回退到进程符号表。
      try {
        return DynamicLibrary.open('libdownload_wrapper.dylib');
      } catch (_) {
        return DynamicLibrary.process();
      }
    } else if (Platform.isAndroid || Platform.isLinux) {
      return DynamicLibrary.open('libdownload_wrapper.so');
    } else if (Platform.isWindows) {
      return DynamicLibrary.open('download_wrapper.dll');
    }
    throw UnsupportedError('Unsupported platform: ${Platform.operatingSystem}');
  }

  static void _bindFunctions() {
    _dwInit = _lib!
        .lookupFunction<
          Int32 Function(Pointer<DwConfig>),
          int Function(Pointer<DwConfig>)
        >('dw_init');

    _dwDestroy = _lib!.lookupFunction<Void Function(), void Function()>(
      'dw_destroy',
    );

    _dwSetConfig = _lib!
        .lookupFunction<
          Int32 Function(Pointer<DwConfig>),
          int Function(Pointer<DwConfig>)
        >('dw_set_config');

    _dwSetNetworkAllowed = _lib!
        .lookupFunction<Void Function(Bool), void Function(bool)>(
          'dw_set_network_allowed',
        );

    _dwSetProgressCallback = _lib!
        .lookupFunction<
          Void Function(Pointer<NativeFunction<DwProgressCallbackNative>>),
          void Function(Pointer<NativeFunction<DwProgressCallbackNative>>)
        >('dw_set_progress_callback');

    _dwSetLogCallback = _lib!
        .lookupFunction<
          Void Function(Pointer<NativeFunction<DwLogCallbackNative>>),
          void Function(Pointer<NativeFunction<DwLogCallbackNative>>)
        >('dw_set_log_callback');

    _dwAddTask = _lib!
        .lookupFunction<
          Int32 Function(Int32, Pointer<DwTaskParams>, Pointer<DwSubmitResult>),
          int Function(int, Pointer<DwTaskParams>, Pointer<DwSubmitResult>)
        >('dw_add_task');

    _dwPauseTask = _lib!
        .lookupFunction<
          Int32 Function(Int32, Int64, Pointer<DwSubmitResult>),
          int Function(int, int, Pointer<DwSubmitResult>)
        >('dw_pause_task');

    _dwDeleteTask = _lib!
        .lookupFunction<
          Int32 Function(Int32, Int64, Int32, Pointer<DwSubmitResult>),
          int Function(int, int, int, Pointer<DwSubmitResult>)
        >('dw_delete_task');

    _dwSubmitResultRelease = _lib!
        .lookupFunction<
          Void Function(Pointer<DwSubmitResult>),
          void Function(Pointer<DwSubmitResult>)
        >('dw_submit_result_release');

    _dwListTasks = _lib!
        .lookupFunction<
          Int32 Function(Pointer<Pointer<DwTaskSnapshot>>, Pointer<Int32>),
          int Function(Pointer<Pointer<DwTaskSnapshot>>, Pointer<Int32>)
        >('dw_list_tasks');

    _dwSetTaskPriority = _lib!
        .lookupFunction<Int32 Function(Int64, Int32), int Function(int, int)>(
          'dw_set_task_priority',
        );

    _dwTaskListFree = _lib!
        .lookupFunction<
          Void Function(Pointer<DwTaskSnapshot>, Int32),
          void Function(Pointer<DwTaskSnapshot>, int)
        >('dw_task_list_free');

    _dwResumeTask = _lib!
        .lookupFunction<
          Int32 Function(Int32, Int64, Pointer<DwSubmitResult>),
          int Function(int, int, Pointer<DwSubmitResult>)
        >('dw_resume_task');

    _dwMagnetToInfoHash = _lib!
        .lookupFunction<
          Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)
        >('dw_magnet_to_info_hash');

    _dwTorrentFileToInfoHash = _lib!
        .lookupFunction<
          Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)
        >('dw_torrent_file_to_info_hash');

    _dwInfoHashToMagnet = _lib!
        .lookupFunction<
          Pointer<Utf8> Function(Int64),
          Pointer<Utf8> Function(int)
        >('dw_info_hash_to_magnet');

    _dwSetFilePriority = _lib!
        .lookupFunction<
          Int32 Function(Int64, Int32, Int32),
          int Function(int, int, int)
        >('dw_set_file_priority');

    _dwParseTorrentFile = _lib!
        .lookupFunction<
          Int32 Function(
            Pointer<Utf8>,
            Pointer<Pointer<Utf8>>,
            Pointer<Pointer<DwFileInfo>>,
            Pointer<Int32>,
          ),
          int Function(
            Pointer<Utf8>,
            Pointer<Pointer<Utf8>>,
            Pointer<Pointer<DwFileInfo>>,
            Pointer<Int32>,
          )
        >('dw_parse_torrent_file');

    _dwGetFileList = _lib!
        .lookupFunction<
          Int32 Function(Int64, Pointer<Pointer<DwFileInfo>>, Pointer<Int32>),
          int Function(int, Pointer<Pointer<DwFileInfo>>, Pointer<Int32>)
        >('dw_get_file_list');

    _dwFileListFree = _lib!
        .lookupFunction<
          Void Function(Pointer<DwFileInfo>, Int32),
          void Function(Pointer<DwFileInfo>, int)
        >('dw_file_list_free');

    _dwFree = _lib!
        .lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)
        >('dw_free');

    _dwLoadTaskFiles = _lib!
        .lookupFunction<
          Int32 Function(Int64, Pointer<Pointer<DwFileInfo>>, Pointer<Int32>),
          int Function(int, Pointer<Pointer<DwFileInfo>>, Pointer<Int32>)
        >('dw_load_task_files');

    _dwGetFileRanges = _lib!
        .lookupFunction<
          Int32 Function(
            Int64,
            Int32,
            Pointer<Pointer<DwByteRange>>,
            Pointer<Int32>,
          ),
          int Function(int, int, Pointer<Pointer<DwByteRange>>, Pointer<Int32>)
        >('dw_get_file_ranges');

    _dwByteRangeFree = _lib!
        .lookupFunction<
          Void Function(Pointer<DwByteRange>, Int32),
          void Function(Pointer<DwByteRange>, int)
        >('dw_byte_range_free');

    _dwSetFilePriorities = _lib!
        .lookupFunction<
          Int32 Function(
            Int64,
            Pointer<Int32>,
            Pointer<Int32>,
            Int32,
            Pointer<DwSubmitResult>,
          ),
          int Function(
            int,
            Pointer<Int32>,
            Pointer<Int32>,
            int,
            Pointer<DwSubmitResult>,
          )
        >('dw_set_file_priorities');

    _dwConfirmFileSelection = _lib!
        .lookupFunction<
          Int32 Function(Int64, Pointer<Int32>, Int32, Pointer<DwSubmitResult>),
          int Function(int, Pointer<Int32>, int, Pointer<DwSubmitResult>)
        >('dw_confirm_file_selection');

    _dwSetPlayingFile = _lib!
        .lookupFunction<
          Int32 Function(Int64, Int32, Int64, Pointer<DwSubmitResult>),
          int Function(int, int, int, Pointer<DwSubmitResult>)
        >('dw_set_playing_file');

    _dwSetPlayPosition = _lib!
        .lookupFunction<
          Int32 Function(Int64, Int32, Int64, Pointer<DwSubmitResult>),
          int Function(int, int, int, Pointer<DwSubmitResult>)
        >('dw_set_play_position');

    _dwGetPlayPosition = _lib!
        .lookupFunction<
          Int32 Function(Int64, Int32, Pointer<Int64>),
          int Function(int, int, Pointer<Int64>)
        >('dw_get_play_position');
  }

  // ========== 生命周期 ==========

  /// 配置并初始化 Downloader
  ///
  /// 首次调用执行 dw_init（初始化引擎 + 应用配置），后续调用执行 dw_set_config
  /// （热更新可变字段）。返回 0 表示成功。
  static int setConfig({
    int defaultParts = 4,
    int maxRetries = 10,
    int maxConcurrentDownloads = 5,
    DwLogLevel logLevel = DwLogLevel.info,
    int statusCallbackIntervalMs = 1000,
    String? proxy,
    String? proxyUsername,
    String? proxyPassword,
  }) {
    final cfg = calloc<DwConfig>();
    cfg.ref.defaultParts = defaultParts;
    cfg.ref.maxRetries = maxRetries;
    cfg.ref.maxConcurrentDownloads = maxConcurrentDownloads;
    cfg.ref.logLevel = logLevel.value;
    cfg.ref.statusCallbackIntervalMs = statusCallbackIntervalMs;

    cfg.ref.proxy = proxy != null ? proxy.toNativeUtf8() : nullptr;
    cfg.ref.proxyUsername = proxyUsername != null
        ? proxyUsername.toNativeUtf8()
        : nullptr;
    cfg.ref.proxyPassword = proxyPassword != null
        ? proxyPassword.toNativeUtf8()
        : nullptr;

    // 其余字段保持 0 / NULL，由库内填充默认值（calloc 已清零）。

    final int result;
    if (!_inited) {
      result = _dwInit!(cfg);
      if (result == 0) _inited = true;
    } else {
      result = _dwSetConfig!(cfg);
    }

    // 释放分配的字符串
    if (cfg.ref.proxy.address != 0) calloc.free(cfg.ref.proxy);
    if (cfg.ref.proxyUsername.address != 0) calloc.free(cfg.ref.proxyUsername);
    if (cfg.ref.proxyPassword.address != 0) calloc.free(cfg.ref.proxyPassword);
    calloc.free(cfg);

    return result;
  }

  /// 销毁 Downloader
  static void destroy() {
    _dwDestroy?.call();
    _inited = false;
  }

  /// 流量闸门：由 App 层根据网络状态主动下发。
  ///
  /// allowed=false 时暂停所有下载与做种流量；
  /// allowed=true 时恢复并唤醒调度。
  static void setNetworkAllowed(bool allowed) {
    _dwSetNetworkAllowed?.call(allowed);
  }

  // ========== 回调注册 ==========

  /// 设置 HTTP 进度回调
  static void setProgressCallback(
    void Function(HttpDownloadTask progress)? callback,
  ) {
    _httpProgressCallback = callback;
    _ensureNativeProgressCallback();
  }

  /// 设置 BT 进度回调
  static void setTorrentProgressCallback(
    void Function(DwBtProgress progress)? callback,
  ) {
    _btProgressCallback = callback;
    _ensureNativeProgressCallback();
  }

  /// 按需注册 / 注销 native 进度回调（任一 Dart 回调存在即注册）
  static void _ensureNativeProgressCallback() {
    if (_httpProgressCallback != null || _btProgressCallback != null) {
      _dwSetProgressCallback!(
        Pointer.fromFunction<DwProgressCallbackNative>(_nativeProgressCallback),
      );
    } else {
      _dwSetProgressCallback!(nullptr);
    }
  }

  /// Native 进度回调桥接（按 protocol 分发到 HTTP / BT）
  static void _nativeProgressCallback(Pointer<DwProgress> progressPtr) {
    if (progressPtr.address == 0) return;

    final protocol = progressPtr.ref.protocol;
    if (protocol == _kProtocolHttp) {
      final cb = _httpProgressCallback;
      if (cb == null) return;
      cb(HttpDownloadTask.fromStruct(progressPtr.ref));
    } else if (protocol == _kProtocolTorrent) {
      final cb = _btProgressCallback;
      if (cb == null) return;
      cb(DwBtProgress.fromStruct(progressPtr.ref));
    }
  }

  /// 设置日志回调
  ///
  /// [callback] 参数说明：
  /// - `level`     ：日志级别（[DwLogLevel]）
  /// - `message`   ：已由库内格式化的日志行
  /// - `traceId`   ：任务追踪 ID
  /// - `timestamp` ：日志生成时刻（Unix 毫秒）
  ///
  /// 说明：C 端 dw_log_cb 额外携带 func / line（源码位置），Dart 侧当前忽略。
  static void setLogCallback(
    void Function(
      DwLogLevel level,
      String message,
      String traceId,
      int timestamp,
    )?
    callback,
  ) {
    if (callback != null) {
      _logCallbackDart = callback;
      _dwSetLogCallback!(
        Pointer.fromFunction<DwLogCallbackNative>(_nativeLogCallback),
      );
    } else {
      _logCallbackDart = null;
      _dwSetLogCallback!(nullptr);
    }
  }

  static void Function(
    DwLogLevel level,
    String message,
    String traceId,
    int timestamp,
  )?
  _logCallbackDart;

  /// Native 日志回调桥接（忽略 func / line）
  static void _nativeLogCallback(
    int level,
    Pointer<Utf8> message,
    Pointer<Utf8> traceId,
    Pointer<Utf8> func,
    int line,
    int timestampUnixMs,
  ) {
    if (_logCallbackDart == null) return;
    final msg = message.address != 0 ? message.toDartString() : '';
    final tid = traceId.address != 0 ? traceId.toDartString() : '';
    final lvl = DwLogLevel.fromValue(level);
    _logCallbackDart!(lvl, msg, tid, timestampUnixMs);
  }

  // ========== 任务接口 ==========

  /// 添加下载任务
  ///
  /// [url] 下载地址（同时作为任务字符串标识 task_id）
  /// [outputPath] 保存目录（不含文件名）
  /// [traceId] 追踪 ID
  ///
  /// 文件名不接受上层指定：库内以磁盘为唯一真相源判重定名，结果经进度回调回报。
  ///
  /// 返回 (返回码, 错误码, 错误消息, 新建任务自增 id)
  static ({int count, DwReason code, String message, int id}) addTask({
    required String url,
    required String outputPath,
    String? traceId,
  }) => _submitHttp(url: url, savePath: outputPath, traceId: traceId);

  /// 恢复任务（HTTP / BT 共用）
  ///
  /// 续传语义已下沉到库内：仅需任务自增 [id]，库内按 id 回读全字段还原引擎参数
  /// 与 resume_data，无需再由上层重建参数结构。
  static ({int count, DwReason code, String message, int id}) resumeTask(
    int id, {
    int protocol = _kProtocolHttp,
  }) {
    final resultPtr = calloc<DwSubmitResult>();

    final rc = _dwResumeTask!(protocol, id, resultPtr);

    final code = DwReason.fromValue(resultPtr.ref.code);
    final msg = resultPtr.ref.message.address != 0
        ? resultPtr.ref.message.toDartString()
        : '';
    final outId = resultPtr.ref.id;

    _dwSubmitResultRelease!(resultPtr);
    calloc.free(resultPtr);

    return (count: rc, code: code, message: msg, id: outId);
  }

  /// HTTP add 实现（续传改由 [resumeTask] 按 id 处理）
  static ({int count, DwReason code, String message, int id}) _submitHttp({
    required String url,
    required String savePath,
    String? traceId,
  }) {
    final params = calloc<DwTaskParams>();
    params.ref.savePath = savePath.toNativeUtf8();
    // filename 留空：库内 add 忽略此字段，文件名由库内判重定名产生。
    params.ref.filename = nullptr;
    params.ref.url = url.toNativeUtf8();
    params.ref.traceId = (traceId ?? '').toNativeUtf8();

    final resultPtr = calloc<DwSubmitResult>();

    final rc = _dwAddTask!(_kProtocolHttp, params, resultPtr);

    final code = DwReason.fromValue(resultPtr.ref.code);
    final msg = resultPtr.ref.message.address != 0
        ? resultPtr.ref.message.toDartString()
        : '';
    final outId = resultPtr.ref.id;

    // 释放
    _dwSubmitResultRelease!(resultPtr);
    calloc.free(params.ref.savePath);
    calloc.free(params.ref.url);
    calloc.free(params.ref.traceId);
    calloc.free(params);
    calloc.free(resultPtr);

    return (count: rc, code: code, message: msg, id: outId);
  }

  /// 暂停任务
  ///
  /// [id] 任务自增 id（由 add / 快照获知）。
  /// 返回 (返回码, 错误码, 错误消息, 回显 id)
  static ({int count, DwReason code, String message, int id}) pauseTask(
    int id, {
    int protocol = _kProtocolHttp,
  }) {
    final resultPtr = calloc<DwSubmitResult>();

    final rc = _dwPauseTask!(protocol, id, resultPtr);

    final code = DwReason.fromValue(resultPtr.ref.code);
    final msg = resultPtr.ref.message.address != 0
        ? resultPtr.ref.message.toDartString()
        : '';
    final outId = resultPtr.ref.id;

    _dwSubmitResultRelease!(resultPtr);
    calloc.free(resultPtr);

    return (count: rc, code: code, message: msg, id: outId);
  }

  /// 删除任务
  ///
  /// [id] 任务自增 id（由 add / 快照获知）。
  /// [deleteFiles] true=同步删除落盘文件（库内待引擎释放资源后异步执行一次）。
  static ({int count, DwReason code, String message, int id}) deleteTask(
    int id, {
    int protocol = _kProtocolHttp,
    bool deleteFiles = false,
  }) {
    final resultPtr = calloc<DwSubmitResult>();

    final rc = _dwDeleteTask!(protocol, id, deleteFiles ? 1 : 0, resultPtr);

    final code = DwReason.fromValue(resultPtr.ref.code);
    final msg = resultPtr.ref.message.address != 0
        ? resultPtr.ref.message.toDartString()
        : '';
    final outId = resultPtr.ref.id;

    _dwSubmitResultRelease!(resultPtr);
    calloc.free(resultPtr);

    return (count: rc, code: code, message: msg, id: outId);
  }

  // ========== 启动恢复 / 队列接口 ==========

  /// 获取全部任务快照（启动时一次性还原列表）
  ///
  /// 返回包含 HTTP 与 BT 两种协议的任务，由调用方按 [DwTaskSnapshotData.protocol]
  /// 分发构造具体任务实例。native 数组在本方法内完成拷贝并释放。
  static List<DwTaskSnapshotData> listTasks() {
    final outTasks = calloc<Pointer<DwTaskSnapshot>>();
    final outCount = calloc<Int32>();

    final result = <DwTaskSnapshotData>[];
    try {
      final rc = _dwListTasks!(outTasks, outCount);
      final arr = outTasks.value;
      if (rc == 0 && arr.address != 0) {
        final count = outCount.value;
        for (int i = 0; i < count; i++) {
          final s = arr[i];
          result.add(
            DwTaskSnapshotData(
              id: s.id,
              url: s.url.address != 0 ? s.url.toDartString() : '',
              infoHash: s.infoHash.address != 0
                  ? s.infoHash.toDartString()
                  : '',
              protocol: s.protocol,
              name: s.name.address != 0 ? s.name.toDartString() : '',
              savePath: s.savePath.address != 0
                  ? s.savePath.toDartString()
                  : '',
              filename: s.filename.address != 0
                  ? s.filename.toDartString()
                  : null,
              wrapDir:
                  s.wrapDir.address != 0 && s.wrapDir.toDartString().isNotEmpty
                  ? s.wrapDir.toDartString()
                  : null,
              status: TaskStatus.fromValue(s.status),
              progress: s.progress,
              totalSize: s.totalSize,
              totalDone: s.totalDone,
              priority: s.priority,
              createdAtMs: s.createdAt,
            ),
          );
        }
        _dwTaskListFree!(arr, count);
      }
    } finally {
      calloc.free(outTasks);
      calloc.free(outCount);
    }
    return result;
  }

  /// 设置任务队列优先级（越大越优先）
  ///
  /// [id] 任务自增 id。
  /// 返回 0 表示成功。
  static int setTaskPriority(int id, int priority) {
    return _dwSetTaskPriority!(id, priority);
  }

  // ========== BT / Torrent 接口 ==========

  /// 添加 BT 任务（磁力链接或 .torrent 文件）
  static ({int count, DwReason code, String message, int id}) addTorrentTask({
    String? infoHash,
    String? magnetLink,
    String? torrentFile,
    required String savePath,
    List<String>? trackers,
  }) => _submitTorrent(
    infoHash: infoHash,
    magnetLink: magnetLink,
    torrentFile: torrentFile,
    savePath: savePath,
    trackers: trackers,
  );

  /// BT add 实现（续传改由 [resumeTask] 按 id 处理，无需重建参数）
  static ({int count, DwReason code, String message, int id}) _submitTorrent({
    String? infoHash,
    String? magnetLink,
    String? torrentFile,
    required String savePath,
    List<String>? trackers,
  }) {
    final params = calloc<DwTaskParams>();
    final idStr = infoHash ?? '';
    params.ref.infoHash = idStr.toNativeUtf8();
    params.ref.savePath = savePath.toNativeUtf8();
    params.ref.filename = nullptr;
    params.ref.url = nullptr;
    params.ref.traceId = idStr.toNativeUtf8();
    params.ref.magnetLink = magnetLink != null
        ? magnetLink.toNativeUtf8()
        : nullptr;
    params.ref.torrentFile = torrentFile != null
        ? torrentFile.toNativeUtf8()
        : nullptr;

    // trackers 数组
    Pointer<Pointer<Utf8>> trackersPtr = nullptr;
    final trackerCount = trackers?.length ?? 0;
    if (trackerCount > 0) {
      trackersPtr = calloc<Pointer<Utf8>>(trackerCount);
      for (int i = 0; i < trackerCount; i++) {
        trackersPtr[i] = trackers![i].toNativeUtf8();
      }
    }
    params.ref.trackers = trackersPtr;
    params.ref.trackerCount = trackerCount;

    // add 阶段不带文件选择 / resume_data（续传由库内按 id 接管）
    params.ref.fileIndexes = nullptr;
    params.ref.fileIndexSize = 0;
    params.ref.resumeData = nullptr;
    params.ref.resumeDataSize = 0;

    // urlSeeds 未使用
    params.ref.urlSeeds = nullptr;
    params.ref.urlSeedCount = 0;

    final resultPtr = calloc<DwSubmitResult>();
    final rc = _dwAddTask!(_kProtocolTorrent, params, resultPtr);

    final code = DwReason.fromValue(resultPtr.ref.code);
    final msg = resultPtr.ref.message.address != 0
        ? resultPtr.ref.message.toDartString()
        : '';
    final outId = resultPtr.ref.id;

    // 释放
    _dwSubmitResultRelease!(resultPtr);
    calloc.free(params.ref.infoHash);
    calloc.free(params.ref.savePath);
    calloc.free(params.ref.traceId);
    if (params.ref.magnetLink.address != 0) calloc.free(params.ref.magnetLink);
    if (params.ref.torrentFile.address != 0) {
      calloc.free(params.ref.torrentFile);
    }
    if (trackersPtr.address != 0) {
      for (int i = 0; i < trackerCount; i++) {
        calloc.free(trackersPtr[i]);
      }
      calloc.free(trackersPtr);
    }
    calloc.free(params);
    calloc.free(resultPtr);

    return (count: rc, code: code, message: msg, id: outId);
  }

  /// 磁力链接 → info_hash（仅解析，不创建任务）
  static String? magnetToInfoHash(String magnet) =>
      _callStringReturn(_dwMagnetToInfoHash!, magnet);

  /// .torrent 文件 → info_hash（仅解析）
  static String? torrentFileToInfoHash(String path) =>
      _callStringReturn(_dwTorrentFileToInfoHash!, path);

  /// 任务 id → 磁力链接（任务需已存在于 session；库内按 id 回读 info_hash）
  static String? infoHashToMagnet(int id) {
    final r = _dwInfoHashToMagnet!(id);
    if (r.address == 0) return null;
    final s = r.toDartString();
    _dwFree!(r.cast());
    return s;
  }

  /// 调用返回堆分配 char* 的 dw_* 函数并转 Dart String（自动 dw_free）
  static String? _callStringReturn(
    Pointer<Utf8> Function(Pointer<Utf8>) fn,
    String arg,
  ) {
    final p = arg.toNativeUtf8();
    try {
      final r = fn(p);
      if (r.address == 0) return null;
      final s = r.toDartString();
      _dwFree!(r.cast());
      return s;
    } finally {
      calloc.free(p);
    }
  }

  /// 暂停 BT 任务（等价于 pauseTask(protocol: TORRENT)）
  static ({int count, DwReason code, String message, int id}) pauseTorrentTask(
    int id,
  ) => pauseTask(id, protocol: _kProtocolTorrent);

  /// 删除 BT 任务（等价于 deleteTask(protocol: TORRENT)）
  static ({int count, DwReason code, String message, int id}) deleteTorrentTask(
    int id, {
    bool deleteFiles = false,
  }) => deleteTask(id, protocol: _kProtocolTorrent, deleteFiles: deleteFiles);

  /// 恢复 BT 任务（等价于 resumeTask(protocol: TORRENT)）
  ///
  /// 续传由库内按 id 回读全字段还原，无需再传 magnetLink / savePath。
  static ({int count, DwReason code, String message, int id}) resumeTorrentTask(
    int id,
  ) => resumeTask(id, protocol: _kProtocolTorrent);

  /// 设置 BT 任务内文件下载优先级（0=不下载，1=正常，7=最高）
  ///
  /// [id] 任务自增 id；库内按 id 回读 info_hash 后调引擎。
  static int setFilePriority(int id, int fileIndex, int priority) {
    return _dwSetFilePriority!(id, fileIndex, priority);
  }

  /// 本地解析 .torrent 文件，返回 info_hash 与文件列表
  static ({String? infoHash, List<DwFileInfoData> files}) parseTorrentFile(
    String path,
  ) {
    final pathPtr = path.toNativeUtf8();
    final outHash = calloc<Pointer<Utf8>>();
    final outFiles = calloc<Pointer<DwFileInfo>>();
    final outCount = calloc<Int32>();
    String? infoHash;
    final files = <DwFileInfoData>[];
    try {
      final rc = _dwParseTorrentFile!(pathPtr, outHash, outFiles, outCount);
      if (rc == 0) {
        if (outHash.value.address != 0) {
          infoHash = outHash.value.toDartString();
          _dwFree!(outHash.value.cast());
        }
        _readFileList(outFiles.value, outCount.value, files);
      }
    } finally {
      calloc.free(pathPtr);
      calloc.free(outHash);
      calloc.free(outFiles);
      calloc.free(outCount);
    }
    return (infoHash: infoHash, files: files);
  }

  /// 获取已存在任务的文件列表（元数据就绪后可用）
  ///
  /// [id] 任务自增 id；库内按 id 回读 info_hash 后调引擎。
  static List<DwFileInfoData> getFileList(int id) {
    final outFiles = calloc<Pointer<DwFileInfo>>();
    final outCount = calloc<Int32>();
    final files = <DwFileInfoData>[];
    try {
      final rc = _dwGetFileList!(id, outFiles, outCount);
      if (rc == 0) {
        _readFileList(outFiles.value, outCount.value, files);
      }
    } finally {
      calloc.free(outFiles);
      calloc.free(outCount);
    }
    return files;
  }

  /// 读取并深拷贝文件列表，随后 dw_file_list_free 释放 native 数组
  static void _readFileList(
    Pointer<DwFileInfo> arr,
    int count,
    List<DwFileInfoData> out,
  ) {
    if (arr.address == 0 || count <= 0) return;
    for (int i = 0; i < count; i++) {
      final f = arr[i];
      out.add(
        DwFileInfoData(
          index: f.index,
          name: f.name.address != 0 ? f.name.toDartString() : '',
          size: f.size,
          type: f.type,
          prefix: f.prefix.address != 0 ? f.prefix.toDartString() : '',
        ),
      );
    }
    _dwFileListFree!(arr, count);
  }

  // ========== 任务文件持久化 ==========

  /// 从数据库加载任务的文件信息（无需引擎运行）
  ///
  /// [id] 任务自增 id；库内按 id 回读 task_id 后查询。
  /// 返回文件信息列表；数据库无记录时返回空列表。
  static List<DwFileInfoData> loadTaskFiles(int id) {
    final outFiles = calloc<Pointer<DwFileInfo>>();
    final outCount = calloc<Int32>();
    final files = <DwFileInfoData>[];
    try {
      final rc = _dwLoadTaskFiles!(id, outFiles, outCount);
      if (rc == 0) {
        _readFileList(outFiles.value, outCount.value, files);
      }
    } finally {
      calloc.free(outFiles);
      calloc.free(outCount);
    }
    return files;
  }

  // ========== 边下边播 ==========

  /// 获取文件内已下载字节区间（已合并连续段）
  ///
  /// [id] 任务自增 id；[fileIndex] 任务内文件索引（HTTP 恒 0）。
  /// 供代理判断目标偏移是否就绪。native 数组在本方法内拷贝并释放。
  static List<DwByteRangeData> getFileRanges(int id, int fileIndex) {
    final outRanges = calloc<Pointer<DwByteRange>>();
    final outCount = calloc<Int32>();
    final ranges = <DwByteRangeData>[];
    try {
      final rc = _dwGetFileRanges!(id, fileIndex, outRanges, outCount);
      if (rc == 0) {
        _readByteRanges(outRanges.value, outCount.value, ranges);
      }
    } finally {
      calloc.free(outRanges);
      calloc.free(outCount);
    }
    return ranges;
  }

  /// 读取并深拷贝区间数组，随后 dw_byte_range_free 释放 native 数组
  static void _readByteRanges(
    Pointer<DwByteRange> arr,
    int count,
    List<DwByteRangeData> out,
  ) {
    if (arr.address == 0 || count <= 0) return;
    for (int i = 0; i < count; i++) {
      final r = arr[i];
      out.add(DwByteRangeData(start: r.start, end: r.end));
    }
    _dwByteRangeFree!(arr, count);
  }

  /// 设置正在播放的文件与起播偏移（触发 piece 提优）
  ///
  /// [id] 任务自增 id；[fileIndex] 文件索引，<0 表示停止提优；
  /// [byteOffset] 文件内起播字节偏移。HTTP 为 no-op。
  static ({int count, DwReason code, String message, int id}) setPlayingFile(
    int id,
    int fileIndex,
    int byteOffset,
  ) {
    final resultPtr = calloc<DwSubmitResult>();

    final rc = _dwSetPlayingFile!(id, fileIndex, byteOffset, resultPtr);

    final code = DwReason.fromValue(resultPtr.ref.code);
    final msg = resultPtr.ref.message.address != 0
        ? resultPtr.ref.message.toDartString()
        : '';
    final outId = resultPtr.ref.id;

    _dwSubmitResultRelease!(resultPtr);
    calloc.free(resultPtr);

    return (count: rc, code: code, message: msg, id: outId);
  }

  /// 批量设置任务内多个文件的下载优先级
  ///
  /// [id] 任务自增 id；[indexes] 文件索引；[priorities] 与之一一对应的优先级。
  /// 两个列表长度需一致。HTTP 为 no-op。
  static ({int count, DwReason code, String message, int id}) setFilePriorities(
    int id,
    List<int> indexes,
    List<int> priorities,
  ) {
    final count = indexes.length;
    final idxPtr = calloc<Int32>(count > 0 ? count : 1);
    final priPtr = calloc<Int32>(count > 0 ? count : 1);
    final resultPtr = calloc<DwSubmitResult>();
    try {
      for (int i = 0; i < count; i++) {
        idxPtr[i] = indexes[i];
        priPtr[i] = priorities[i];
      }
      final rc = _dwSetFilePriorities!(id, idxPtr, priPtr, count, resultPtr);

      final code = DwReason.fromValue(resultPtr.ref.code);
      final msg = resultPtr.ref.message.address != 0
          ? resultPtr.ref.message.toDartString()
          : '';
      final outId = resultPtr.ref.id;

      _dwSubmitResultRelease!(resultPtr);
      return (count: rc, code: code, message: msg, id: outId);
    } finally {
      calloc.free(idxPtr);
      calloc.free(priPtr);
      calloc.free(resultPtr);
    }
  }

  /// 确认 BT 任务的文件选择（RESOLVING 状态机确认入口）
  ///
  /// [id] 任务自增 id；[indexes] 选中的文件索引，空列表表示下载全部。
  /// 库内置确认位并落库：任务解析就绪后自动开下；暂停/错误态任务重新入队。
  static ({int count, DwReason code, String message, int id})
  confirmFileSelection(int id, List<int> indexes) {
    final count = indexes.length;
    final idxPtr = count > 0 ? calloc<Int32>(count) : nullptr;
    final resultPtr = calloc<DwSubmitResult>();
    try {
      for (int i = 0; i < count; i++) {
        idxPtr[i] = indexes[i];
      }
      final rc = _dwConfirmFileSelection!(id, idxPtr, count, resultPtr);

      final code = DwReason.fromValue(resultPtr.ref.code);
      final msg = resultPtr.ref.message.address != 0
          ? resultPtr.ref.message.toDartString()
          : '';
      final outId = resultPtr.ref.id;

      _dwSubmitResultRelease!(resultPtr);
      return (count: rc, code: code, message: msg, id: outId);
    } finally {
      if (idxPtr.address != 0) calloc.free(idxPtr);
      calloc.free(resultPtr);
    }
  }

  /// 保存播放进度（毫秒）到数据库
  ///
  /// [id] 任务自增 id；[fileIndex] 文件索引；[positionMs] 播放位置（毫秒）。
  static ({int count, DwReason code, String message, int id}) setPlayPosition(
    int id,
    int fileIndex,
    int positionMs,
  ) {
    final resultPtr = calloc<DwSubmitResult>();

    final rc = _dwSetPlayPosition!(id, fileIndex, positionMs, resultPtr);

    final code = DwReason.fromValue(resultPtr.ref.code);
    final msg = resultPtr.ref.message.address != 0
        ? resultPtr.ref.message.toDartString()
        : '';
    final outId = resultPtr.ref.id;

    _dwSubmitResultRelease!(resultPtr);
    calloc.free(resultPtr);

    return (count: rc, code: code, message: msg, id: outId);
  }

  /// 读取播放进度（毫秒），无记录返回 0
  ///
  /// [id] 任务自增 id；[fileIndex] 文件索引。
  static int getPlayPosition(int id, int fileIndex) {
    final outPos = calloc<Int64>();
    try {
      final rc = _dwGetPlayPosition!(id, fileIndex, outPos);
      if (rc != 0) return 0;
      return outPos.value;
    } finally {
      calloc.free(outPos);
    }
  }
}
