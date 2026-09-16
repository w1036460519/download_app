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

// 任务键类型（对应 dw_key_type_t）
//   HTTP  → naturalKey = url
//   BT    → naturalKey = info_hash
//   LOCAL → naturalKey = content_root
const int kKeyTypeHttp = 0;
const int kKeyTypeBt = 1;
const int kKeyTypeLocal = 2;

// ========== 任务唯一键（值对象 + FFI 映射） ==========

/// 任务唯一键（值对象，对应 C 端 `dw_task_key_t`）
///
/// 复合主键 `(keyType, naturalKey)`：
///   - HTTP 任务：naturalKey = url
///   - BT   任务：naturalKey = info_hash
///   - LOCAL 任务：naturalKey = content_root
///
/// 作为 Map 主键、对象标识与 FFI 交互的统一抽象。
class TaskKey {
  final int keyType; // _kKeyTypeHttp / _kKeyTypeBt / _kKeyTypeLocal
  final String naturalKey;

  const TaskKey({required this.keyType, required this.naturalKey});

  factory TaskKey.http(String url) =>
      TaskKey(keyType: kKeyTypeHttp, naturalKey: url);
  factory TaskKey.bt(String infoHash) =>
      TaskKey(keyType: kKeyTypeBt, naturalKey: infoHash);
  factory TaskKey.local(String contentRoot) =>
      TaskKey(keyType: kKeyTypeLocal, naturalKey: contentRoot);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TaskKey &&
          other.keyType == keyType &&
          other.naturalKey == naturalKey);

  @override
  int get hashCode => Object.hash(keyType, naturalKey);

  @override
  String toString() => 'TaskKey($keyType, $naturalKey)';
}

/// 任务唯一键的 C ABI 映射（对应 `dw_task_key_t`）
///
/// 输入时（函数入参）：naturalKey 由调用方持有，调用期间须保持有效。
/// 输出时（嵌入 DwProgress / DwSubmitResult / DwTaskSnapshot）：naturalKey
/// 由库分配并随宿主结构体释放（dw_submit_result_release / dw_task_list_free）。
///
/// clientId 不在本结构中：clientId 由 App 启动时经 `dw_config_t.clientId`
/// 注入 session，所有任务的 clientId 均取自 session 配置。
base class DwTaskKey extends Struct {
  @Int32()
  external int keyType; // dw_key_type_t
  external Pointer<Utf8> naturalKey;
}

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

  // ===== 扩展字段（追加，保持既有字段偏移） =====

  @Int32()
  external int source; // 0=本地任务 1=本地文件 2=远程文件

  // 任务唯一键（内嵌，替代旧 clientId + taskId）
  external DwTaskKey key;

  // ===== HTTP 特有字段 =====
  @Int32()
  external int supportRange;

  external Pointer<Utf8> etag;
  external Pointer<Utf8> lastModified;

  // ===== BT 特有字段 =====
  @Double()
  external double uploadRate;

  // ===== content_root（追加，保持既有字段偏移） =====
  // save_path 下的实际根目录名。物理路径 = outputPath / contentRoot。
  external Pointer<Utf8> contentRoot;
}

/// 添加 / 恢复任务参数（对应 dw_task_params_t）
base class DwTaskParams extends Struct {
  // ===== 通用字段 =====
  external Pointer<Utf8> clientId;
  external Pointer<Utf8> savePath;

  external Pointer<Uint8> resumeData;

  @IntPtr()
  external int resumeDataSize;

  // ===== HTTP 特有 =====
  external Pointer<Utf8> url;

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

  external Pointer<Int32> priorityFileIndexes;

  @Int32()
  external int priorityFileIndexSize;

  external Pointer<Pointer<Utf8>> urlSeeds;

  @Int32()
  external int urlSeedCount;

  // ===== 队列（通用，追加保持 ABI 兼容） =====
  // 队列优先级：越大越优先，默认 0；同级按提交顺序 FIFO。
  @Int32()
  external int priority;

  // 来源：0=本地任务 1=本地文件 2=远程文件；默认 0。
  @Int32()
  external int source;
}

/// 同步返回结果（对应 dw_submit_result_t）
///
/// 任务标识不在此返回：调用方已知入参 key。
base class DwSubmitResult extends Struct {
  @Int32()
  external int code;

  external Pointer<Utf8> message;
}

/// 任务列表快照（对应 dw_task_snapshot_t）
///
/// 由 dw_list_tasks 返回，用于启动时一次性还原任务列表。
/// 字段顺序、类型必须与 C 结构体严格一致。
base class DwTaskSnapshot extends Struct {
  // 任务唯一键置于最前（替代旧 clientId + taskId 字段）
  external DwTaskKey key;

  external Pointer<Utf8> url; // HTTP 识别键与展示；BT 为空串
  external Pointer<Utf8> infoHash; // BT 识别键与展示；HTTP 为空串

  @Int32()
  external int protocol; // dw_protocol_t

  external Pointer<Utf8> name;
  external Pointer<Utf8> savePath;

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

  @Int64()
  external int modifiedAt; // Unix 毫秒

  @Int32()
  external int source; // 0=本地任务 1=本地文件 2=远程文件

  external Pointer<Utf8> contentRoot; // save_path 下的实际根目录名
}

/// 任务快照数据（Dart 侧值对象，与 native 内存解耦）
///
/// 从 [DwTaskSnapshot] 深拷贝而来，调用方无需关心 native 生命周期。
class DwTaskSnapshotData {
  /// 任务唯一键（keyType + naturalKey）；naturalKey 由库分配
  final TaskKey key;

  final String url; // HTTP 识别键；BT 为空串
  final String infoHash; // BT 识别键；HTTP 为空串
  final int protocol;
  final String name; // 任务显示名称
  final String savePath; // 用户提供的 save_path（恒不变）
  final String? filename; // content_root 内的主文件名
  final String contentRoot; // save_path 下的实际根目录名
  final TaskStatus status;
  final double progress;
  final int totalSize;
  final int totalDone;
  final int priority;
  final int createdAtMs;
  final int source; // 0=本地任务 1=本地文件 2=远程文件

  const DwTaskSnapshotData({
    required this.key,
    required this.url,
    required this.infoHash,
    required this.protocol,
    required this.name,
    required this.savePath,
    required this.filename,
    required this.contentRoot,
    required this.status,
    required this.progress,
    required this.totalSize,
    required this.totalDone,
    required this.priority,
    required this.createdAtMs,
    this.source = 0,
  });

  /// 展示名：name 字段已含可能的 (n) 后缀，直接透传。
  String get displayName => name;

  /// 兼容旧 API：等同于 `key.naturalKey`。
  String get taskId => key.naturalKey;
}

/// BT 文件信息（对应 dw_file_info_t）
///
/// 字段顺序与 C 端 dw_file_info_t 严格一致：Dart FFI 按本结构大小
/// 计算数组步进。
base class DwFileInfo extends Struct {
  @Int32()
  external int index;

  external Pointer<Utf8> name;

  @Int64()
  external int size;

  external Pointer<Utf8> ext;

  @Int32()
  external int status;

  @Int64()
  external int offset;

  @Int64()
  external int downloadedBytes;

  @Int64()
  external int playPositionMs;
}

/// BT 文件信息数据（Dart 侧值对象）
///
/// 扁平文件列表：name 为相对路径（含目录），ext 为后缀。
/// offset 为文件在 torrent 全局字节流中的起始偏移（HTTP 单文件恒为 0）。
class DwFileInfoData {
  final int index;
  final String name;
  final int size;
  final String ext;
  final int status;
  final int offset;
  final int downloadedBytes;
  final int playPositionMs;

  const DwFileInfoData({
    required this.index,
    required this.name,
    required this.size,
    this.ext = '',
    this.status = 0,
    this.offset = 0,
    this.downloadedBytes = 0,
    this.playPositionMs = 0,
  });

  /// 保存目录下的相对路径（已含种子根目录段），拼接物理路径用
  String get relPath => name;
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
  /// 任务唯一键（keyType + naturalKey）
  final TaskKey key;

  final String infoHash;
  final String name; // 种子原始显示名（STATUS_UPDATE 可覆盖）
  final String? filename; // content_root 内的主文件名
  final String savePath; // 用户提供的 save_path（恒不变）
  final String contentRoot; // save_path 下的实际根目录名
  final TaskStatus status;
  final double progress;
  final int totalSize;
  final int totalDone;
  final int downloadRate;
  final int uploadRate;
  final int totalUpload;
  final int source; // 0=本地任务 1=本地文件 2=远程文件

  const DwBtProgress({
    required this.key,
    required this.infoHash,
    required this.name,
    required this.filename,
    required this.savePath,
    required this.contentRoot,
    required this.status,
    required this.progress,
    required this.totalSize,
    required this.totalDone,
    required this.downloadRate,
    required this.uploadRate,
    required this.totalUpload,
    this.source = 0,
  });

  /// 展示名：name 字段已含可能的 (n) 后缀，直接透传。
  String get displayName => name;

  /// 兼容旧 API：等同于 `key.naturalKey`。
  String get taskId => key.naturalKey;

  /// 从 C 端 dw_progress_t 构造（BT 协议识别键为 info_hash）
  factory DwBtProgress.fromStruct(DwProgress p) {
    final hash = p.infoHash.address != 0 ? p.infoHash.toDartString() : '';
    final key = TaskKey(
      keyType: p.key.keyType,
      naturalKey: p.key.naturalKey.address != 0
          ? p.key.naturalKey.toDartString()
          : hash,
    );
    return DwBtProgress(
      key: key,
      infoHash: hash,
      name: p.name.address != 0 ? p.name.toDartString() : '',
      filename: null, // 原生结构体无此字段，暂置 null
      savePath: p.outputPath.address != 0 ? p.outputPath.toDartString() : '',
      contentRoot: p.contentRoot.address != 0
          ? p.contentRoot.toDartString()
          : '',
      status: TaskStatus.fromValue(p.taskStatus),
      progress: p.progress,
      totalSize: p.totalSize,
      totalDone: p.totalDone,
      downloadRate: p.downloadRate >= 0 ? p.downloadRate.toInt() : -1,
      uploadRate: p.uploadRate >= 0 ? p.uploadRate.toInt() : -1,
      totalUpload: 0, // 原生结构体无此字段，暂置 0
      source: p.source,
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

  // 终端唯一标识（32字符hex），初始化时由调用方传入。
  external Pointer<Utf8> clientId;
}

// ========== 回调类型定义 ==========

/// 进度回调 Native 签名（对应 dw_progress_cb）
typedef DwProgressCallbackNative = Void Function(Pointer<DwProgress> progress);

/// 日志回调 Native 签名（对应 dw_log_cb）
///
/// 相比旧版新增 func / line 两个参数。
typedef DwLogCallbackNative = Void Function(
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
    Pointer<Utf8> clientId,
    Pointer<DwTaskParams> params,
    Pointer<DwSubmitResult> outResult,
    int force,
  )?
  _dwAddTask;
  static int Function(
    int protocol,
    Pointer<Utf8> clientId,
    Pointer<DwTaskKey> key,
    Pointer<DwSubmitResult> outResult,
  )?
  _dwPauseTask;
  static int Function(
    int protocol,
    Pointer<Utf8> clientId,
    Pointer<DwTaskKey> key,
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
  static int Function(Pointer<DwTaskKey> key, int priority)? _dwSetTaskPriority;
  static void Function(Pointer<DwTaskSnapshot> tasks, int count)?
  _dwTaskListFree;

  // ----- BT 专用 -----
  static int Function(
    int protocol,
    Pointer<Utf8> clientId,
    Pointer<DwTaskKey> key,
    Pointer<Pointer<Utf8>> trackers,
    int trackerCount,
    Pointer<DwSubmitResult> outResult,
  )?
  _dwResumeTask;
  static Pointer<Utf8> Function(Pointer<Utf8> magnet)? _dwMagnetToInfoHash;
  static Pointer<Utf8> Function(Pointer<Utf8> path)? _dwTorrentFileToInfoHash;
  static Pointer<Utf8> Function(Pointer<DwTaskKey> key)? _dwInfoHashToMagnet;
  static int Function(
    Pointer<DwTaskKey> key,
    Pointer<Pointer<DwFileInfo>> outFiles,
    Pointer<Int32> outCount,
  )?
  _dwGetFileList;
  static void Function(Pointer<DwFileInfo> files, int count)? _dwFileListFree;
  static void Function(Pointer<Void> ptr)? _dwFree;

  // ----- 任务文件持久化 -----
  static int Function(
    Pointer<DwTaskKey> key,
    Pointer<Pointer<DwFileInfo>> outFiles,
    Pointer<Int32> outCount,
  )?
  _dwLoadTaskFiles;

  // ----- 边下边播（播放区间 / 提优 / 播放进度） -----
  static int Function(
    Pointer<DwTaskKey> key,
    int fileIndex,
    Pointer<Pointer<DwByteRange>> outRanges,
    Pointer<Int32> outCount,
  )?
  _dwGetFileRanges;
  static void Function(Pointer<DwByteRange> ranges, int count)?
  _dwByteRangeFree;
  static int Function(
    Pointer<DwTaskKey> key,
    int fileIndex,
    int byteOffset,
    Pointer<DwSubmitResult> outResult,
  )?
  _dwSetPlayingFile;
  static int Function(
    Pointer<DwTaskKey> key,
    int fileIndex,
    int positionMs,
    Pointer<DwSubmitResult> outResult,
  )?
  _dwSetPlayPosition;
  static int Function(
    Pointer<DwTaskKey> key,
    int fileIndex,
    Pointer<Int64> outPositionMs,
  )?
  _dwGetPlayPosition;

  // ----- 本地文件浏览与管理 -----
  static int Function(
    Pointer<Utf8> savePath,
    Pointer<Pointer<DwTaskSnapshot>> outTasks,
    Pointer<Int32> outCount,
  )?
  _dwScanLocalTasks;
  static int Function(
    Pointer<Utf8> savePath,
    Pointer<Int32> outInvalidatedCount,
  )?
  _dwValidateLocalTasks;
  static int Function(Pointer<Utf8> savePath)? _dwClearLocalTasks;
  static int Function(Pointer<DwTaskKey> key)? _dwDeleteLocalEntry;

  // 进度回调 Dart 层缓存（按协议分发）
  static void Function(HttpDownloadTask progress)? _httpProgressCallback;
  static void Function(DwBtProgress progress)? _btProgressCallback;

  /// 初始化库
  ///
  /// 支持重复调用（库已加载时直接返回）。
  ///
  /// 平台对应库文件（按 Abi.current() 精确匹配）：
  /// - macOS        : `download-macos-universal.dylib`（回退单架构名 / process()）
  /// - iOS          : 静态链接，走 `DynamicLibrary.process()`
  /// - Linux        : `download-linux-{x64|arm64}.so`
  /// - Windows      : `download-windows-{x64|arm64}.dll`
  /// - Android      : `download-android-{arm64|x64}.so`
  static void initialize() {
    if (_lib != null) return;
    _lib = _loadLibrary();
    _bindFunctions();
  }

  /// 加载动态库（按 Abi.current() 精确匹配平台与架构）
  static DynamicLibrary _loadLibrary() {
    // iOS 静态链接进 Runner，无独立动态库文件，从进程符号表查找。
    if (Platform.isIOS) {
      return DynamicLibrary.process();
    }

    final libName = switch (Abi.current()) {
      // macOS：优先 universal（CI 合并产物），回退单架构名（开发阶段）。
      Abi.macosArm64 || Abi.macosX64 => _macosLibName(),
      // Linux
      Abi.linuxX64 => 'download-linux-x64.so',
      Abi.linuxArm64 => 'download-linux-arm64.so',
      // Windows
      Abi.windowsX64 => 'download-windows-x64.dll',
      Abi.windowsArm64 => 'download-windows-arm64.dll',
      // Android：仅支持 arm64（真机）和 x64（模拟器）
      Abi.androidArm64 => 'download-android-arm64.so',
      Abi.androidX64 => 'download-android-x64.so',
      _ => throw UnsupportedError('Unsupported ABI: ${Abi.current()}'),
    };

    try {
      return DynamicLibrary.open(libName);
    } catch (_) {
      // macOS 回退到进程符号表（Xcode 已将 dylib 嵌入 Frameworks）。
      if (Platform.isMacOS) {
        return DynamicLibrary.process();
      }
      rethrow;
    }
  }

  /// macOS 库名解析：优先 universal（CI 发布产物），回退单架构名（本地开发）。
  static String _macosLibName() {
    // 尝试 universal 名称（CI lipo 合并后）。
    // 若不存在则回退到当前架构的单架构名称（本地 cmake 构建产物）。
    final archSuffix = Abi.current() == Abi.macosArm64 ? 'arm64' : 'x64';
    return 'download-macos-$archSuffix.dylib';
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
          Int32 Function(
            Int32,
            Pointer<Utf8>,
            Pointer<DwTaskParams>,
            Pointer<DwSubmitResult>,
            Int32,
          ),
          int Function(
            int,
            Pointer<Utf8>,
            Pointer<DwTaskParams>,
            Pointer<DwSubmitResult>,
            int,
          )
        >('dw_add_task');

    _dwPauseTask = _lib!
        .lookupFunction<
          Int32 Function(
            Int32,
            Pointer<Utf8>,
            Pointer<DwTaskKey>,
            Pointer<DwSubmitResult>,
          ),
          int Function(
            int,
            Pointer<Utf8>,
            Pointer<DwTaskKey>,
            Pointer<DwSubmitResult>,
          )
        >('dw_pause_task');

    _dwDeleteTask = _lib!
        .lookupFunction<
          Int32 Function(
            Int32,
            Pointer<Utf8>,
            Pointer<DwTaskKey>,
            Int32,
            Pointer<DwSubmitResult>,
          ),
          int Function(
            int,
            Pointer<Utf8>,
            Pointer<DwTaskKey>,
            int,
            Pointer<DwSubmitResult>,
          )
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
        .lookupFunction<
          Int32 Function(Pointer<DwTaskKey>, Int32),
          int Function(Pointer<DwTaskKey>, int)
        >('dw_set_task_priority');

    _dwTaskListFree = _lib!
        .lookupFunction<
          Void Function(Pointer<DwTaskSnapshot>, Int32),
          void Function(Pointer<DwTaskSnapshot>, int)
        >('dw_task_list_free');

    _dwResumeTask = _lib!
        .lookupFunction<
          Int32 Function(
            Int32,
            Pointer<Utf8>,
            Pointer<DwTaskKey>,
            Pointer<Pointer<Utf8>>,
            Int32,
            Pointer<DwSubmitResult>,
          ),
          int Function(
            int,
            Pointer<Utf8>,
            Pointer<DwTaskKey>,
            Pointer<Pointer<Utf8>>,
            int,
            Pointer<DwSubmitResult>,
          )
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
          Pointer<Utf8> Function(Pointer<DwTaskKey>),
          Pointer<Utf8> Function(Pointer<DwTaskKey>)
        >('dw_info_hash_to_magnet');

    _dwGetFileList = _lib!
        .lookupFunction<
          Int32 Function(
            Pointer<DwTaskKey>,
            Pointer<Pointer<DwFileInfo>>,
            Pointer<Int32>,
          ),
          int Function(
            Pointer<DwTaskKey>,
            Pointer<Pointer<DwFileInfo>>,
            Pointer<Int32>,
          )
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
          Int32 Function(
            Pointer<DwTaskKey>,
            Pointer<Pointer<DwFileInfo>>,
            Pointer<Int32>,
          ),
          int Function(
            Pointer<DwTaskKey>,
            Pointer<Pointer<DwFileInfo>>,
            Pointer<Int32>,
          )
        >('dw_load_task_files');

    _dwGetFileRanges = _lib!
        .lookupFunction<
          Int32 Function(
            Pointer<DwTaskKey>,
            Int32,
            Pointer<Pointer<DwByteRange>>,
            Pointer<Int32>,
          ),
          int Function(
            Pointer<DwTaskKey>,
            int,
            Pointer<Pointer<DwByteRange>>,
            Pointer<Int32>,
          )
        >('dw_get_file_ranges');

    _dwByteRangeFree = _lib!
        .lookupFunction<
          Void Function(Pointer<DwByteRange>, Int32),
          void Function(Pointer<DwByteRange>, int)
        >('dw_byte_range_free');

    _dwSetPlayingFile = _lib!
        .lookupFunction<
          Int32 Function(
            Pointer<DwTaskKey>,
            Int32,
            Int64,
            Pointer<DwSubmitResult>,
          ),
          int Function(Pointer<DwTaskKey>, int, int, Pointer<DwSubmitResult>)
        >('dw_set_playing_file');

    _dwSetPlayPosition = _lib!
        .lookupFunction<
          Int32 Function(
            Pointer<DwTaskKey>,
            Int32,
            Int64,
            Pointer<DwSubmitResult>,
          ),
          int Function(Pointer<DwTaskKey>, int, int, Pointer<DwSubmitResult>)
        >('dw_set_play_position');

    _dwGetPlayPosition = _lib!
        .lookupFunction<
          Int32 Function(Pointer<DwTaskKey>, Int32, Pointer<Int64>),
          int Function(Pointer<DwTaskKey>, int, Pointer<Int64>)
        >('dw_get_play_position');

    _dwScanLocalTasks = _lib!
        .lookupFunction<
          Int32 Function(
            Pointer<Utf8>,
            Pointer<Pointer<DwTaskSnapshot>>,
            Pointer<Int32>,
          ),
          int Function(
            Pointer<Utf8>,
            Pointer<Pointer<DwTaskSnapshot>>,
            Pointer<Int32>,
          )
        >('dw_scan_local_tasks');

    _dwValidateLocalTasks = _lib!
        .lookupFunction<
          Int32 Function(Pointer<Utf8>, Pointer<Int32>),
          int Function(Pointer<Utf8>, Pointer<Int32>)
        >('dw_validate_local_tasks');

    _dwClearLocalTasks = _lib!
        .lookupFunction<
          Int32 Function(Pointer<Utf8>),
          int Function(Pointer<Utf8>)
        >('dw_clear_local_tasks');

    _dwDeleteLocalEntry = _lib!
        .lookupFunction<
          Int32 Function(Pointer<DwTaskKey>),
          int Function(Pointer<DwTaskKey>)
        >('dw_delete_local_entry');
  }

  // ========== 生命周期 ==========

  // ========== TaskKey 工具 ==========

  /// 从 Dart TaskKey 分配 native DwTaskKey（输入参数用），调用方负责 [_freeTaskKey]
  static Pointer<DwTaskKey> _allocTaskKey(TaskKey key) {
    final ptr = calloc<DwTaskKey>();
    ptr.ref.keyType = key.keyType;
    ptr.ref.naturalKey = key.naturalKey.toNativeUtf8();
    return ptr;
  }

  /// 释放 _allocTaskKey 分配的 native DwTaskKey
  static void _freeTaskKey(Pointer<DwTaskKey> ptr) {
    if (ptr.address == 0) return;
    if (ptr.ref.naturalKey.address != 0) {
      calloc.free(ptr.ref.naturalKey);
    }
    calloc.free(ptr);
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
  /// [clientId] 客户端标识（必填）
  /// [url] 下载地址（同时作为 HTTP 任务识别键）
  /// [outputPath] 保存目录（不含文件名）
  ///
  /// 文件名不接受上层指定：库内以磁盘为唯一真相源判重定名，结果经进度回调回报。
  ///
  /// 返回 (返回码, 错误码, 错误消息, 回填的 TaskKey)
  static ({int count, DwReason code, String message, TaskKey? key}) addTask({
    required String clientId,
    required String url,
    required String outputPath,
  }) => _submitHttp(clientId: clientId, url: url, savePath: outputPath);

  /// 恢复任务（HTTP / BT 共用）
  ///
  /// [protocol] 协议类型。
  /// [clientId] 客户端标识（必填）。
  /// [key] 任务唯一键。
  /// 续传语义已下沉到库内：仅需 TaskKey，库内按 key 回读全字段还原引擎参数
  /// 与 resume_data，无需再由上层重建参数结构。
  static ({int count, DwReason code, String message, TaskKey? key}) resumeTask({
    required int protocol,
    required String clientId,
    required TaskKey key,
  }) {
    final resultPtr = calloc<DwSubmitResult>();
    final nativeKey = _allocTaskKey(key);
    final nativeClientId = clientId.toNativeUtf8();
    try {
      final rc = _dwResumeTask!(
        protocol,
        nativeClientId,
        nativeKey,
        nullptr,
        0,
        resultPtr,
      );
      return (
        count: rc,
        code: DwReason.fromValue(resultPtr.ref.code),
        message: resultPtr.ref.message.address != 0
            ? resultPtr.ref.message.toDartString()
            : '',
        key: key,
      );
    } finally {
      _dwSubmitResultRelease!(resultPtr);
      calloc.free(nativeClientId);
      _freeTaskKey(nativeKey);
      calloc.free(resultPtr);
    }
  }

  /// HTTP add 实现（续传改由 [resumeTask] 按 key 处理）
  static ({int count, DwReason code, String message, TaskKey? key})
  _submitHttp({
    required String clientId,
    required String url,
    required String savePath,
  }) {
    final params = calloc<DwTaskParams>();
    params.ref.clientId = clientId.toNativeUtf8();
    params.ref.savePath = savePath.toNativeUtf8();
    params.ref.url = url.toNativeUtf8();

    final nativeClientId = clientId.toNativeUtf8();
    final resultPtr = calloc<DwSubmitResult>();
    try {
      final rc = _dwAddTask!(
        _kProtocolHttp,
        nativeClientId,
        params,
        resultPtr,
        0,
      );
      return (
        count: rc,
        code: DwReason.fromValue(resultPtr.ref.code),
        message: resultPtr.ref.message.address != 0
            ? resultPtr.ref.message.toDartString()
            : '',
        key: null,
      );
    } finally {
      _dwSubmitResultRelease!(resultPtr);
      calloc.free(nativeClientId);
      calloc.free(params.ref.clientId);
      calloc.free(params.ref.savePath);
      calloc.free(params.ref.url);
      calloc.free(params);
      calloc.free(resultPtr);
    }
  }

  /// 暂停任务
  ///
  /// [protocol] 协议类型。
  /// [clientId] 客户端标识（必填）。
  /// [key] 任务唯一键（keyType + naturalKey）。
  /// 返回 (返回码, 错误码, 错误消息, 回显 TaskKey)
  static ({int count, DwReason code, String message, TaskKey? key}) pauseTask({
    required int protocol,
    required String clientId,
    required TaskKey key,
  }) {
    final resultPtr = calloc<DwSubmitResult>();
    final nativeKey = _allocTaskKey(key);
    final nativeClientId = clientId.toNativeUtf8();
    try {
      final rc = _dwPauseTask!(protocol, nativeClientId, nativeKey, resultPtr);
      return (
        count: rc,
        code: DwReason.fromValue(resultPtr.ref.code),
        message: resultPtr.ref.message.address != 0
            ? resultPtr.ref.message.toDartString()
            : '',
        key: key,
      );
    } finally {
      _dwSubmitResultRelease!(resultPtr);
      calloc.free(nativeClientId);
      _freeTaskKey(nativeKey);
      calloc.free(resultPtr);
    }
  }

  /// 删除任务
  ///
  /// [protocol] 协议类型。
  /// [clientId] 客户端标识（必填）。
  /// [key] 任务唯一键（keyType + naturalKey）。
  /// [deleteFiles] true=同步删除落盘文件（库内待引擎释放资源后异步执行一次）。
  static ({int count, DwReason code, String message, TaskKey? key}) deleteTask({
    required int protocol,
    required String clientId,
    required TaskKey key,
    bool deleteFiles = false,
  }) {
    final resultPtr = calloc<DwSubmitResult>();
    final nativeKey = _allocTaskKey(key);
    final nativeClientId = clientId.toNativeUtf8();
    try {
      final rc = _dwDeleteTask!(
        protocol,
        nativeClientId,
        nativeKey,
        deleteFiles ? 1 : 0,
        resultPtr,
      );
      return (
        count: rc,
        code: DwReason.fromValue(resultPtr.ref.code),
        message: resultPtr.ref.message.address != 0
            ? resultPtr.ref.message.toDartString()
            : '',
        key: key,
      );
    } finally {
      _dwSubmitResultRelease!(resultPtr);
      calloc.free(nativeClientId);
      _freeTaskKey(nativeKey);
      calloc.free(resultPtr);
    }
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
          final key = TaskKey(
            keyType: s.key.keyType,
            naturalKey: s.key.naturalKey.address != 0
                ? s.key.naturalKey.toDartString()
                : '',
          );
          result.add(
            DwTaskSnapshotData(
              key: key,
              url: s.url.address != 0 ? s.url.toDartString() : '',
              infoHash: s.infoHash.address != 0
                  ? s.infoHash.toDartString()
                  : '',
              protocol: s.protocol,
              name: s.name.address != 0 ? s.name.toDartString() : '',
              savePath: s.savePath.address != 0
                  ? s.savePath.toDartString()
                  : '',
              filename: null, // 原生结构体无此字段
              contentRoot: s.contentRoot.address != 0
                  ? s.contentRoot.toDartString()
                  : '',
              status: TaskStatus.fromValue(s.status),
              progress: s.progress,
              totalSize: s.totalSize,
              totalDone: s.totalDone,
              priority: s.priority,
              createdAtMs: s.createdAt,
              source: s.source,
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
  /// [key] 任务唯一键。
  /// 返回 0 表示成功。
  static int setTaskPriority(TaskKey key, int priority) {
    final nativeKey = _allocTaskKey(key);
    try {
      return _dwSetTaskPriority!(nativeKey, priority);
    } finally {
      _freeTaskKey(nativeKey);
    }
  }

  // ========== BT / Torrent 接口 ==========

  /// 添加 BT 任务（磁力链接或 .torrent 文件）
  static ({int count, DwReason code, String message, TaskKey? key})
  addTorrentTask({
    required String clientId,
    String? infoHash,
    String? magnetLink,
    String? torrentFile,
    required String savePath,
    List<String>? trackers,
    List<int>? fileIndexes,
  }) => _submitTorrent(
    clientId: clientId,
    infoHash: infoHash,
    magnetLink: magnetLink,
    torrentFile: torrentFile,
    savePath: savePath,
    trackers: trackers,
    fileIndexes: fileIndexes,
  );

  /// BT add 实现（续传改由 [resumeTask] 按 key 处理，无需重建参数）
  static ({int count, DwReason code, String message, TaskKey? key})
  _submitTorrent({
    required String clientId,
    String? infoHash,
    String? magnetLink,
    String? torrentFile,
    required String savePath,
    List<String>? trackers,
    List<int>? fileIndexes,
  }) {
    final params = calloc<DwTaskParams>();
    final idStr = infoHash ?? '';
    params.ref.clientId = clientId.toNativeUtf8();
    params.ref.infoHash = idStr.toNativeUtf8();
    params.ref.savePath = savePath.toNativeUtf8();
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

    // 文件选择：空列表表示下载全部，非空表示指定文件
    Pointer<Int32> fileIndexesPtr = nullptr;
    final fileIndexCount = fileIndexes?.length ?? 0;
    if (fileIndexCount > 0) {
      fileIndexesPtr = calloc<Int32>(fileIndexCount);
      for (int i = 0; i < fileIndexCount; i++) {
        fileIndexesPtr[i] = fileIndexes![i];
      }
    }
    params.ref.fileIndexes = fileIndexesPtr;
    params.ref.fileIndexSize = fileIndexCount;
    params.ref.resumeData = nullptr;
    params.ref.resumeDataSize = 0;

    // urlSeeds 未使用
    params.ref.urlSeeds = nullptr;
    params.ref.urlSeedCount = 0;

    final nativeClientId = clientId.toNativeUtf8();
    final resultPtr = calloc<DwSubmitResult>();
    try {
      final rc = _dwAddTask!(
        _kProtocolTorrent,
        nativeClientId,
        params,
        resultPtr,
        0,
      );
      return (
        count: rc,
        code: DwReason.fromValue(resultPtr.ref.code),
        message: resultPtr.ref.message.address != 0
            ? resultPtr.ref.message.toDartString()
            : '',
        key: null,
      );
    } finally {
      _dwSubmitResultRelease!(resultPtr);
      calloc.free(nativeClientId);
      calloc.free(params.ref.clientId);
      calloc.free(params.ref.infoHash);
      calloc.free(params.ref.savePath);
      if (params.ref.magnetLink.address != 0) {
        calloc.free(params.ref.magnetLink);
      }
      if (params.ref.torrentFile.address != 0) {
        calloc.free(params.ref.torrentFile);
      }
      if (trackersPtr.address != 0) {
        for (int i = 0; i < trackerCount; i++) {
          calloc.free(trackersPtr[i]);
        }
        calloc.free(trackersPtr);
      }
      if (fileIndexesPtr.address != 0) {
        calloc.free(fileIndexesPtr);
      }
      calloc.free(params);
      calloc.free(resultPtr);
    }
  }

  /// 磁力链接 → info_hash（仅解析，不创建任务）
  static String? magnetToInfoHash(String magnet) =>
      _callStringReturn(_dwMagnetToInfoHash!, magnet);

  /// .torrent 文件 → info_hash（仅解析）
  static String? torrentFileToInfoHash(String path) =>
      _callStringReturn(_dwTorrentFileToInfoHash!, path);

  /// 任务 key → 磁力链接（任务需已存在于 session；库内按 key 回读 info_hash）
  static String? infoHashToMagnet(TaskKey key) {
    final nativeKey = _allocTaskKey(key);
    try {
      final r = _dwInfoHashToMagnet!(nativeKey);
      if (r.address == 0) return null;
      final s = r.toDartString();
      _dwFree!(r.cast());
      return s;
    } finally {
      _freeTaskKey(nativeKey);
    }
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

  /// 暂停 BT 任务（keyType = BT，naturalKey = info_hash）
  static ({int count, DwReason code, String message, TaskKey? key})
  pauseTorrentTask({required String clientId, required String infoHash}) =>
      pauseTask(
        protocol: _kProtocolTorrent,
        clientId: clientId,
        key: TaskKey.bt(infoHash),
      );

  /// 删除 BT 任务（keyType = BT，naturalKey = info_hash）
  static ({int count, DwReason code, String message, TaskKey? key})
  deleteTorrentTask({
    required String clientId,
    required String infoHash,
    bool deleteFiles = false,
  }) => deleteTask(
    protocol: _kProtocolTorrent,
    clientId: clientId,
    key: TaskKey.bt(infoHash),
    deleteFiles: deleteFiles,
  );

  /// 恢复 BT 任务（keyType = BT，naturalKey = info_hash）
  ///
  /// 续传由库内按 key 回读全字段还原，无需再传 magnetLink / savePath。
  static ({int count, DwReason code, String message, TaskKey? key})
  resumeTorrentTask({required String clientId, required String infoHash}) =>
      resumeTask(
        protocol: _kProtocolTorrent,
        clientId: clientId,
        key: TaskKey.bt(infoHash),
      );

  /// 获取已存在任务的文件列表（元数据就绪后可用）
  ///
  /// [key] 任务唯一键。
  static List<DwFileInfoData> getFileList(TaskKey key) {
    final outFiles = calloc<Pointer<DwFileInfo>>();
    final outCount = calloc<Int32>();
    final files = <DwFileInfoData>[];
    final nativeKey = _allocTaskKey(key);
    try {
      final rc = _dwGetFileList!(nativeKey, outFiles, outCount);
      if (rc == 0) {
        _readFileList(outFiles.value, outCount.value, files);
      }
    } finally {
      _freeTaskKey(nativeKey);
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
          ext: f.ext.address != 0 ? f.ext.toDartString() : '',
          status: f.status,
          offset: f.offset,
          downloadedBytes: f.downloadedBytes,
          playPositionMs: f.playPositionMs,
        ),
      );
    }
    _dwFileListFree!(arr, count);
  }

  // ========== 任务文件持久化 ==========

  /// 从数据库加载任务的文件信息（无需引擎运行）
  ///
  /// [key] 任务唯一键。
  /// 返回文件信息列表；数据库无记录时返回空列表。
  static List<DwFileInfoData> loadTaskFiles(TaskKey key) {
    final outFiles = calloc<Pointer<DwFileInfo>>();
    final outCount = calloc<Int32>();
    final files = <DwFileInfoData>[];
    final nativeKey = _allocTaskKey(key);
    try {
      final rc = _dwLoadTaskFiles!(nativeKey, outFiles, outCount);
      if (rc == 0) {
        _readFileList(outFiles.value, outCount.value, files);
      }
    } finally {
      _freeTaskKey(nativeKey);
      calloc.free(outFiles);
      calloc.free(outCount);
    }
    return files;
  }

  // ========== 边下边播 ==========

  /// 获取文件内已下载字节区间（已合并连续段）
  ///
  /// [key] 任务唯一键；[fileIndex] 任务内文件索引（HTTP 恒 0）。
  /// 供代理判断目标偏移是否就绪。native 数组在本方法内拷贝并释放。
  static List<DwByteRangeData> getFileRanges(TaskKey key, int fileIndex) {
    final outRanges = calloc<Pointer<DwByteRange>>();
    final outCount = calloc<Int32>();
    final ranges = <DwByteRangeData>[];
    final nativeKey = _allocTaskKey(key);
    try {
      final rc = _dwGetFileRanges!(nativeKey, fileIndex, outRanges, outCount);
      if (rc == 0) {
        _readByteRanges(outRanges.value, outCount.value, ranges);
      }
    } finally {
      _freeTaskKey(nativeKey);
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
  /// [key] 任务唯一键；[fileIndex] 文件索引，<0 表示停止提优；
  /// [byteOffset] 文件内起播字节偏移。HTTP 为 no-op。
  static ({int count, DwReason code, String message, TaskKey? key})
  setPlayingFile(TaskKey key, int fileIndex, int byteOffset) {
    final resultPtr = calloc<DwSubmitResult>();
    final nativeKey = _allocTaskKey(key);
    try {
      final rc = _dwSetPlayingFile!(
        nativeKey,
        fileIndex,
        byteOffset,
        resultPtr,
      );
      return (
        count: rc,
        code: DwReason.fromValue(resultPtr.ref.code),
        message: resultPtr.ref.message.address != 0
            ? resultPtr.ref.message.toDartString()
            : '',
        key: key,
      );
    } finally {
      _dwSubmitResultRelease!(resultPtr);
      _freeTaskKey(nativeKey);
      calloc.free(resultPtr);
    }
  }

  /// 保存播放进度（毫秒）到数据库
  ///
  /// [key] 任务唯一键；[fileIndex] 文件索引；[positionMs] 播放位置（毫秒）。
  static ({int count, DwReason code, String message, TaskKey? key})
  setPlayPosition(TaskKey key, int fileIndex, int positionMs) {
    final resultPtr = calloc<DwSubmitResult>();
    final nativeKey = _allocTaskKey(key);
    try {
      final rc = _dwSetPlayPosition!(
        nativeKey,
        fileIndex,
        positionMs,
        resultPtr,
      );
      return (
        count: rc,
        code: DwReason.fromValue(resultPtr.ref.code),
        message: resultPtr.ref.message.address != 0
            ? resultPtr.ref.message.toDartString()
            : '',
        key: key,
      );
    } finally {
      _dwSubmitResultRelease!(resultPtr);
      _freeTaskKey(nativeKey);
      calloc.free(resultPtr);
    }
  }

  /// 读取播放进度（毫秒），无记录返回 0
  ///
  /// [key] 任务唯一键；[fileIndex] 文件索引。
  static int getPlayPosition(TaskKey key, int fileIndex) {
    final outPos = calloc<Int64>();
    final nativeKey = _allocTaskKey(key);
    try {
      final rc = _dwGetPlayPosition!(nativeKey, fileIndex, outPos);
      if (rc != 0) return 0;
      return outPos.value;
    } finally {
      _freeTaskKey(nativeKey);
      calloc.free(outPos);
    }
  }

  // ========== 本地文件浏览与管理 ==========

  /// 增量扫描本地文件任务
  ///
  /// 扫描目录，将非下载任务占用且尚未登记的条目注册为本地文件任务。
  /// 已有任务不做任何处理（增量添加，不删除旧记录）。
  /// 仅返回本次新增的任务快照。
  /// [savePath] 下载目录路径。
  static List<DwTaskSnapshotData> scanLocalTasks(String savePath) {
    final savePathPtr = savePath.toNativeUtf8();
    final outTasks = calloc<Pointer<DwTaskSnapshot>>();
    final outCount = calloc<Int32>();
    final result = <DwTaskSnapshotData>[];
    try {
      final rc = _dwScanLocalTasks!(savePathPtr, outTasks, outCount);
      if (rc == 0) {
        final arr = outTasks.value;
        final count = outCount.value;
        if (arr.address != 0 && count > 0) {
          for (int i = 0; i < count; i++) {
            final s = arr[i];
            final key = TaskKey(
              keyType: s.key.keyType,
              naturalKey: s.key.naturalKey.address != 0
                  ? s.key.naturalKey.toDartString()
                  : '',
            );
            result.add(
              DwTaskSnapshotData(
                key: key,
                url: s.url.address != 0 ? s.url.toDartString() : '',
                infoHash: s.infoHash.address != 0
                    ? s.infoHash.toDartString()
                    : '',
                protocol: s.protocol,
                name: s.name.address != 0 ? s.name.toDartString() : '',
                savePath: s.savePath.address != 0
                    ? s.savePath.toDartString()
                    : '',
                filename: null, // 原生结构体无此字段
                contentRoot: s.contentRoot.address != 0
                    ? s.contentRoot.toDartString()
                    : '',
                status: TaskStatus.fromValue(s.status),
                progress: s.progress,
                totalSize: s.totalSize,
                totalDone: s.totalDone,
                priority: s.priority,
                createdAtMs: s.createdAt,
                source: s.source,
              ),
            );
          }
          _dwTaskListFree!(arr, count);
        }
      }
    } finally {
      calloc.free(savePathPtr);
      calloc.free(outTasks);
      calloc.free(outCount);
    }
    return result;
  }

  /// 校验本地文件任务的存在性
  ///
  /// 遍历 save_path 下所有 source=1 且未失效的任务，检查物理文件是否仍存在。
  /// 不存在的任务状态迁移为 INVALIDATED。
  /// 返回本次新标记为失效的任务数量。
  static int validateLocalTasks(String savePath) {
    final savePathPtr = savePath.toNativeUtf8();
    final outCount = calloc<Int32>();
    try {
      final rc = _dwValidateLocalTasks!(savePathPtr, outCount);
      return rc == 0 ? outCount.value : 0;
    } finally {
      calloc.free(savePathPtr);
      calloc.free(outCount);
    }
  }

  /// 全量清理指定 save_path 下的非下载任务（source IN (1,2)）
  ///
  /// 删除物理文件 + DB 记录，不涉及 engine 层。
  /// [savePath] 下载目录路径。
  static int clearLocalTasks(String savePath) {
    final savePathPtr = savePath.toNativeUtf8();
    try {
      return _dwClearLocalTasks!(savePathPtr);
    } finally {
      calloc.free(savePathPtr);
    }
  }

  /// 删除本地文件任务（source=1）
  ///
  /// 仅 DB + 磁盘清理，不涉及 engine 层。
  /// [key] 任务唯一键（keyType = LOCAL，naturalKey = content_root）。
  static int deleteLocalEntry(TaskKey key) {
    final nativeKey = _allocTaskKey(key);
    try {
      return _dwDeleteLocalEntry!(nativeKey);
    } finally {
      _freeTaskKey(nativeKey);
    }
  }
}
