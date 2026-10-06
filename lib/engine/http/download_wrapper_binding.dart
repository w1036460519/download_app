import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'package:download_app/task_status.dart';

/// Download Wrapper FFI 绑定（JSON ABI）
///
/// 与 download_wrapper 现行 C ABI 一一对应：
///   - 任务类接口统一为 `DW_API char *dw_xxx(const char *params_json)`，
///     JSON 进、JSON 出，返回串经 dw_free 释放；
///   - 统一响应格式：成功 `{"code":0[,"data":{...}]}`，
///     失败 `{"code":<dw_reason_t>,"message":"..."}`；
///   - 进度回调 payload 为 FileRecord JSON（core/file_record.h，1 任务 = 1 行）；
///   - 全局唯一 clientId 缓存于本绑定，所有接口自动携带。
///
/// 对象定义参照 download_wrapper：本文件中的 Dart 值对象字段与 C 端
/// JSON 序列化输出逐字段对应，禁止在 Dart 侧自创字段语义。

// HTTP 协议标识（对应 dw_protocol_t.DW_PROTOCOL_HTTP）
const int _kProtocolHttp = 0;

// BT/Torrent 协议标识（对应 dw_protocol_t.DW_PROTOCOL_TORRENT）
const int _kProtocolTorrent = 1;

// 本地文件协议标识（对应 dw_protocol_t.DW_PROTOCOL_LOCAL）
const int _kProtocolLocal = 2;

// 任务键类型别名（与 dw_protocol_t 同值域）
//   HTTP  → naturalKey = url
//   BT    → naturalKey = info_hash
//   LOCAL → naturalKey = content_root
const int kKeyTypeHttp = _kProtocolHttp;
const int kKeyTypeBt = _kProtocolTorrent;
const int kKeyTypeLocal = _kProtocolLocal;

// 任务来源（对应 dw_source_t）
//   LOCAL_FILE  → 本地文件条目，无引擎对应
//   HTTP_TASK   → 用户主动添加的 HTTP 下载任务
//   BT_TASK     → 用户主动添加的 BT 下载任务
const int kSourceLocalFile = 0;
const int kSourceHttpTask = 1;
const int kSourceBtTask = 2;

// ========== 任务唯一键（值对象） ==========

/// 任务唯一键（Dart 侧值对象）
///
/// C ABI 无对应结构体：接口入参拆为 `(protocol, natural_key)` 平铺进 JSON，
/// clientId 统一由本绑定从 session 配置缓存后自动携带。
class TaskKey {
  final int keyType; // kKeyTypeHttp / kKeyTypeBt / kKeyTypeLocal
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

// ========== 值对象（字段定义参照 download_wrapper 序列化输出） ==========

/// 任务记录（对应 C 端 FileRecord JSON，见 wrapper src/core/file_record.h）
///
/// C 端 `dw_list_tasks` 的 data.tasks[] 元素与进度回调 payload 均为本结构；
/// 1 任务 = 1 行，root_name 即 content_root 语义（save_path 下的最终根名）。
class DwFileRecordData {
  /// 自增主键（0=未落库）
  final int id;

  /// 客户端标识
  final String clientId;

  /// 任务来源：0=本地文件 1=HTTP 任务 2=BT 任务（dw_source_t）
  final int type;

  /// 远程标识
  final bool isRemote;

  /// 保存目录（用户指定，恒不变）
  final String savePath;

  /// 重名/包装前的原始根名（未重名时与 rootName 相同）
  final String originalRootName;

  /// 最终根名（save_path 下的实际根目录/文件名，content_root 语义）
  final String rootName;

  /// 磁盘根实体全路径（save_path/root_name）；占位空串，元数据解析后回填
  final String fullPath;

  /// true=目录 false=文件
  final bool fileType;

  /// 文件后缀（不含点，如 mp4）；目录为空
  final String ext;

  /// 元数据已解析
  final bool parsed;

  /// 关联任务协议（dw_protocol_t；本地条目为 LOCAL）
  final int taskProtocol;

  /// 关联任务的 natural_key（HTTP=url, BT=info_hash；本地条目为空）
  final String taskNaturalKey;

  /// 任务状态原始值（dw_task_status_t）
  final int statusValue;

  /// 总字节；-1=未知
  final int totalSize;

  /// 已完成字节
  final int totalDone;

  /// 下载速率（B/s）；-1=未知（C 端 to_json 已输出，旧包缺失时回退 -1）
  final int downloadRate;

  /// 上传速率（B/s）；-1=未知；HTTP 恒 -1
  final int uploadRate;

  /// 队列优先级（越大越优先）
  final int priority;

  /// 错误原因原始值（dw_reason_t）；仅 ERROR 态有效
  final int reasonValue;

  /// 错误文本 / 状态描述
  final String message;

  /// 创建时间（Unix 毫秒）
  final int createdAt;

  /// 最近修改时间（Unix 毫秒）
  final int modifiedAt;

  /// 删除标识（wrapper 推送删除事件时为 true，前端据此从列表移除）
  final bool isDelete;

  const DwFileRecordData({
    required this.id,
    required this.clientId,
    required this.type,
    required this.isRemote,
    required this.savePath,
    required this.originalRootName,
    required this.rootName,
    required this.fullPath,
    required this.fileType,
    required this.ext,
    required this.parsed,
    required this.taskProtocol,
    required this.taskNaturalKey,
    required this.statusValue,
    required this.totalSize,
    required this.totalDone,
    this.downloadRate = -1,
    this.uploadRate = -1,
    required this.priority,
    required this.reasonValue,
    required this.message,
    required this.createdAt,
    required this.modifiedAt,
    this.isDelete = false,
  });

  /// FileRecord JSON → 值对象（字段名与 C 端 to_json 输出逐字段对应）
  factory DwFileRecordData.fromJson(Map<String, dynamic> json) {
    return DwFileRecordData(
      id: (json['id'] as num?)?.toInt() ?? 0,
      clientId: json['client_id'] as String? ?? '',
      type: (json['type'] as num?)?.toInt() ?? kSourceLocalFile,
      isRemote: json['is_remote'] as bool? ?? false,
      savePath: json['save_path'] as String? ?? '',
      originalRootName: json['original_root_name'] as String? ?? '',
      rootName: json['root_name'] as String? ?? '',
      fullPath: json['full_path'] as String? ?? '',
      fileType: json['file_type'] as bool? ?? true,
      ext: json['ext'] as String? ?? '',
      parsed: json['parsed'] as bool? ?? false,
      taskProtocol: (json['task_protocol'] as num?)?.toInt() ?? kKeyTypeLocal,
      taskNaturalKey: json['task_natural_key'] as String? ?? '',
      statusValue: (json['status'] as num?)?.toInt() ?? 0,
      totalSize: (json['total_size'] as num?)?.toInt() ?? -1,
      totalDone: (json['total_done'] as num?)?.toInt() ?? 0,
      downloadRate: (json['download_rate'] as num?)?.toInt() ?? -1,
      uploadRate: (json['upload_rate'] as num?)?.toInt() ?? -1,
      priority: (json['priority'] as num?)?.toInt() ?? 0,
      reasonValue: (json['reason'] as num?)?.toInt() ?? 0,
      message: json['message'] as String? ?? '',
      createdAt: (json['created_at'] as num?)?.toInt() ?? 0,
      modifiedAt: (json['modified_at'] as num?)?.toInt() ?? 0,
      isDelete: json['is_delete'] as bool? ?? false,
    );
  }

  // ---- 派生访问器 ----

  /// 任务状态
  TaskStatus get status => TaskStatus.fromValue(statusValue);

  /// 错误原因（仅 ERROR 态有效）
  DwReason get reason => DwReason.fromValue(reasonValue);

  /// 任务唯一键：本地条目 natural_key 为空时回退 rootName（content_root 语义）
  TaskKey get key => TaskKey(
    keyType: taskProtocol,
    naturalKey: taskNaturalKey.isNotEmpty ? taskNaturalKey : rootName,
  );

  /// 任务显示名（= root_name）
  String get name => rootName;

  /// content_root 语义（= root_name），兼容旧快照消费方
  String get contentRoot => rootName;

  /// 下载 URL：仅 HTTP 任务有值（识别键即 url）
  String get url => taskProtocol == kKeyTypeHttp ? taskNaturalKey : '';

  /// info_hash：仅 BT 任务有值（识别键即 info_hash）
  String get infoHash => taskProtocol == kKeyTypeBt ? taskNaturalKey : '';

  /// 协议（兼容旧快照消费方）
  int get protocol => taskProtocol;

  /// 来源（兼容旧快照消费方）
  int get source => type;

  /// 进度 0.0-1.0；总量未知时 -1
  double get progress => totalSize > 0 ? totalDone / totalSize : -1.0;

  /// 创建时间（兼容旧快照消费方）
  int get createdAtMs => createdAt;

  /// 最近修改时间（兼容旧快照消费方）
  int get modifiedAtMs => modifiedAt;

  /// 主文件名（= root_name；C 端 FileRecord 无独立 filename 字段）
  String? get filename => rootName.isNotEmpty ? rootName : null;
}

/// 文件信息（对应 C 端 FileInfo JSON，见 wrapper src/internal/file_info.h）
///
/// 来源：dw_parse_torrent_file 响应的 data.files[]。
/// name 为相对路径（含目录），fullPath 为库侧算出的完整物理路径。
class DwFileInfoData {
  final int index;

  /// 相对路径（含目录）
  final String name;

  /// 完整物理路径（save_path + name）
  final String fullPath;

  /// 文件字节数
  final int size;

  /// 后缀（不含点，如 mkv）
  final String ext;

  /// 文件状态：0=下载中，1=磁盘已删除，2=完成正常
  final int status;

  /// 文件在 torrent 全局字节流中的起始偏移（HTTP 单文件恒为 0）
  final int offset;

  /// 已下载字节数
  final int downloadedBytes;

  /// 是否被选中下载（BT 文件选择）
  final bool selected;

  /// 是否目录
  final bool isDir;

  /// 已下载区间 [[start, end], ...]（end 含）
  final List<List<int>> segments;

  const DwFileInfoData({
    required this.index,
    required this.name,
    this.fullPath = '',
    required this.size,
    this.ext = '',
    this.status = 0,
    this.offset = 0,
    this.downloadedBytes = 0,
    this.selected = true,
    this.isDir = false,
    this.segments = const [],
  });

  /// FileInfo JSON → 值对象
  factory DwFileInfoData.fromJson(Map<String, dynamic> json) {
    final rawSegments = json['segments'] as List? ?? const [];
    return DwFileInfoData(
      index: (json['index'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
      fullPath: json['full_path'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      ext: json['ext'] as String? ?? '',
      status: (json['status'] as num?)?.toInt() ?? 0,
      offset: (json['offset'] as num?)?.toInt() ?? 0,
      downloadedBytes: (json['downloaded_bytes'] as num?)?.toInt() ?? 0,
      selected: json['selected'] as bool? ?? true,
      isDir: json['is_dir'] as bool? ?? false,
      segments: rawSegments
          .map((s) => (s as List).map((v) => (v as num).toInt()).toList())
          .toList(),
    );
  }

  /// 保存目录下的相对路径（已含种子根目录段）
  String get relPath => name;
}

/// 文件内已下载字节区间（对应 data.ranges [[start, end]]，end 含闭区间）
class DwByteRangeData {
  final int start; // 文件内起始字节（含）
  final int end; // 文件内结束字节（含）

  const DwByteRangeData({required this.start, required this.end});
}

/// BT 进度推送数据（从 FileRecord JSON 构造，BT 协议分发）
class DwBtProgress {
  /// 任务唯一键（keyType + naturalKey）
  final TaskKey key;

  final String infoHash;
  final String name; // 种子显示名（= root_name）
  final String? filename; // 主文件名（= root_name）
  final String savePath; // 用户提供的 save_path（恒不变）
  final String contentRoot; // save_path 下的实际根名
  final TaskStatus status;
  final double progress;
  final int totalSize;
  final int totalDone;
  final int downloadRate; // B/s；旧版 C 端包未输出速率时回退 -1
  final int uploadRate; // 同上；HTTP 引擎恒 -1
  final int source; // dw_source_t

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
    required this.source,
  });

  /// 展示名：name 字段已含可能的 (n) 后缀，直接透传。
  String get displayName => name;

  /// 兼容旧 API：等同于 `key.naturalKey`。
  String get taskId => key.naturalKey;

  /// 从 FileRecord JSON 构造（BT 协议识别键为 info_hash）
  factory DwBtProgress.fromRecord(DwFileRecordData r) {
    return DwBtProgress(
      key: r.key,
      infoHash: r.infoHash,
      name: r.rootName,
      filename: r.filename,
      savePath: r.savePath,
      contentRoot: r.rootName,
      status: r.status,
      progress: r.progress,
      totalSize: r.totalSize,
      totalDone: r.totalDone,
      downloadRate: r.downloadRate,
      uploadRate: r.uploadRate,
      source: r.type,
    );
  }
}

/// JSON 形态接口的统一 Native/Dart 签名：char *fn(const char *params_json)
typedef DwJsonCallNative = Pointer<Utf8> Function(Pointer<Utf8> paramsJson);
typedef DwJsonCallDart = Pointer<Utf8> Function(Pointer<Utf8> paramsJson);

/// 同步操作结果（对齐 C 端统一响应：code / message / data）
typedef OperationResult = ({
  int count,
  DwReason code,
  String message,
  TaskKey? key,
});

// ========== 回调类型定义 ==========

/// 进度回调 Native 签名（对应 dw_progress_cb）
///
/// C 端在后台线程同步调用，json 指针仅在回调期间有效。
/// NativeCallable.listener 处理器内必须立即 toDartString 拷贝。
typedef DwProgressCallbackNative = Void Function(Pointer<Utf8> json);

// ========== FFI 绑定类 ==========

/// Download Wrapper FFI 绑定（全局单例模式，无需持有句柄）
class DownloadWrapperBinding {
  static DynamicLibrary? _lib;

  /// 是否已调用过 dw_init
  static bool _inited = false;

  // ========== 函数指针（全部对齐 C 端现行签名） ==========

  static DwJsonCallDart? _dwInit; // dw_init(config_json)
  static void Function()? _dwDestroy; // dw_destroy(void)
  static DwJsonCallDart? _dwSetConfig; // dw_set_config(config_json)
  static DwJsonCallDart? _dwAddTask;
  static DwJsonCallDart? _dwPauseTask;
  static DwJsonCallDart? _dwResumeTask;
  static DwJsonCallDart? _dwDeleteTask;
  static DwJsonCallDart? _dwParseMagnet;
  static DwJsonCallDart? _dwParseTorrentFile;
  static DwJsonCallDart? _dwInfoHashToMagnet;
  static DwJsonCallDart? _dwGetFileRanges;
  static DwJsonCallDart? _dwGetTaskFileInfo;
  static DwJsonCallDart? _dwSetPlayPosition;
  static DwJsonCallDart? _dwGetPlayPosition;
  static DwJsonCallDart? _dwListTasks;
  static DwJsonCallDart? _dwSetTaskPriority;
  static DwJsonCallDart? _dwScanLocalFile;
  static void Function(Pointer<Void> ptr)? _dwFree;
  static NativeCallable<DwProgressCallbackNative>? _progressCallable;
  static void Function(Pointer<NativeFunction<DwProgressCallbackNative>>)?
  _dwSetProgressCallback;

  /// 初始化库
  ///
  /// 支持重复调用（库已加载时直接返回）。
  /// 绑定失败时清空 _lib 并抛出异常（fail-fast），杜绝半初始化状态：
  /// 所有符号要么全部就绪，要么整体不可用。
  ///
  /// 平台对应库文件（按 Abi.current() 精确匹配）：
  /// - macOS        : `download-macos-universal.dylib`（打开失败时回退 process()）
  /// - iOS          : 静态链接，走 `DynamicLibrary.process()`
  /// - Linux        : `download-linux-{x64|arm64}.so`
  /// - Windows      : `download-windows-{x64|arm64}.dll`
  /// - Android      : `download-android-{arm64|x64}.so`
  static void initialize() {
    if (_lib != null) return;
    final lib = _loadLibrary();
    _bindFunctions(lib);
    _lib = lib;
  }

  /// 加载动态库（按 Abi.current() 精确匹配平台与架构）
  static DynamicLibrary _loadLibrary() {
    // iOS 静态链接进 Runner，无独立动态库文件，从进程符号表查找。
    if (Platform.isIOS) {
      return DynamicLibrary.process();
    }

    // 测试 / 脚本环境可用 DW_LIB_PATH 指定 dylib 绝对路径，
    // 绕开宿主进程的库搜索路径限制（flutter test 无法使用 DYLD_LIBRARY_PATH）。
    final envPath = Platform.environment['DW_LIB_PATH'];
    if (envPath != null && envPath.isNotEmpty) {
      return DynamicLibrary.open(envPath);
    }

    final libName = switch (Abi.current()) {
      // macOS：统一加载 universal（lipo 合并产物，install name 同名）。
      Abi.macosArm64 || Abi.macosX64 => 'download-macos-universal.dylib',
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

  /// 绑定全部 dw_* 符号（任一缺失直接抛出，fail-fast）
  static void _bindFunctions(DynamicLibrary lib) {
    DwJsonCallDart bindJson(String name) =>
        lib.lookupFunction<DwJsonCallNative, DwJsonCallDart>(name);

    _dwInit = bindJson('dw_init');
    _dwDestroy = lib.lookupFunction<Void Function(), void Function()>(
      'dw_destroy',
    );
    _dwSetConfig = bindJson('dw_set_config');
    _dwAddTask = bindJson('dw_add_task');
    _dwPauseTask = bindJson('dw_pause_task');
    _dwResumeTask = bindJson('dw_resume_task');
    _dwDeleteTask = bindJson('dw_delete_task');
    _dwParseMagnet = bindJson('dw_parse_magnet');
    _dwParseTorrentFile = bindJson('dw_parse_torrent_file');
    _dwInfoHashToMagnet = bindJson('dw_info_hash_to_magnet');
    _dwGetFileRanges = bindJson('dw_get_file_ranges');
    _dwGetTaskFileInfo = bindJson('dw_get_task_file_info');
    _dwSetPlayPosition = bindJson('dw_set_play_position');
    _dwGetPlayPosition = bindJson('dw_get_play_position');
    _dwListTasks = bindJson('dw_list_tasks');
    _dwSetTaskPriority = bindJson('dw_set_task_priority');
    _dwScanLocalFile = bindJson('dw_scan_local_file');
    _dwFree = lib
        .lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)
        >('dw_free');
    _dwSetProgressCallback = lib
        .lookupFunction<
          Void Function(Pointer<NativeFunction<DwProgressCallbackNative>>),
          void Function(Pointer<NativeFunction<DwProgressCallbackNative>>)
        >('dw_set_progress_callback');
  }

  // ========== 进度回调 ==========

  /// Dart 侧进度回调（main isolate 上执行，String 已由 FFI 运行时拷贝）
  static void Function(String json)? _progressCallback;

  /// 注册进度回调
  ///
  /// wrapper 的 maintenance_loop 周期性将脏记录序列化为 JSON 后通过
  /// dw_progress_cb 推送。使用 NativeCallable.listener 将后台线程的回调
  /// 安全投递到 main isolate，FFI 运行时自动完成 `Pointer<Utf8>` → String 深拷贝。
  /// [callback] 为 null 时注销回调。
  static void setProgressCallback(void Function(String json)? callback) {
    _progressCallback = callback;
    if (_dwSetProgressCallback == null) return;
    if (callback != null) {
      // 创建 listener：C 端后台线程调用 → FFI 运行时投递到 main isolate
      _progressCallable = NativeCallable<DwProgressCallbackNative>.listener(
        _onProgressPointer,
      );
      _dwSetProgressCallback!(_progressCallable!.nativeFunction);
    } else {
      _dwSetProgressCallback!(nullptr);
      _progressCallable?.close();
      _progressCallable = null;
    }
  }

  /// 进度回调入口（main isolate 上执行）
  ///
  /// C 端 emit_progress 用 strdup 堆分配，所有权交给 Dart 侧释放。
  /// 立即 toDartString 深拷贝 + dw_free 释放，再交给业务回调处理。
  static void _onProgressPointer(Pointer<Utf8> jsonPtr) {
    if (jsonPtr.address == 0) return;
    final json = jsonPtr.toDartString();
    _dwFree?.call(jsonPtr.cast<Void>());
    _progressCallback?.call(json);
  }

  // ========== 统一调用骨架 ==========

  /// 调用 JSON 形态接口：nativeUtf8 → 调用 → 解码 → dw_free
  ///
  /// 返回完整响应对象；C 端返回 NULL 时返回 null。
  static Map<String, dynamic>? _callJson(DwJsonCallDart fn, String paramsJson) {
    final p = paramsJson.toNativeUtf8();
    try {
      final r = fn(p);
      if (r.address == 0) return null;
      final s = r.toDartString();
      _dwFree!(r.cast());
      return jsonDecode(s) as Map<String, dynamic>;
    } finally {
      calloc.free(p);
    }
  }

  /// 调用操作类接口并解析统一响应（code / message / data）
  static ({int code, String message, Map<String, dynamic>? data}) _callAction(
    DwJsonCallDart? fn,
    Map<String, dynamic> params,
  ) {
    final resp = _callJson(fn!, jsonEncode(params));
    if (resp == null) {
      return (code: DwReason.error.value, message: '库无响应', data: null);
    }
    return (
      code: (resp['code'] as num?)?.toInt() ?? DwReason.error.value,
      message: resp['message'] as String? ?? '',
      data: resp['data'] as Map<String, dynamic>?,
    );
  }

  /// session 级 clientId：由 [setConfig] 写入，所有接口自动携带。
  static String _clientId = '';

  /// 组装任务身份 JSON 字段（protocol / client_id / natural_key）
  static Map<String, dynamic> _identity(TaskKey key) => {
    'protocol': key.keyType,
    'client_id': _clientId,
    'natural_key': key.naturalKey,
  };

  // ========== 生命周期 ==========

  /// 配置并初始化 Downloader
  ///
  /// 首次调用执行 dw_init（初始化引擎 + 应用配置），后续调用执行 dw_set_config
  /// （热更新可变字段）。返回 0 表示成功。
  ///
  /// [clientId] 终端唯一标识，库内以此隔离多客户端任务；同时缓存到本绑定，
  /// 后续所有接口自动携带，调用方无需重复传入。
  /// [trackers] BT 默认 tracker 列表；C 端仅在 dw_init 时生效（热更新无效）。
  ///
  /// JSON 字段名与 wrapper src/internal/config.h 的 from_json 一一对应。
  static int setConfig({
    required String clientId,
    int defaultParts = 4,
    int maxRetries = 10,
    int maxConcurrentDownloads = 5,
    DwLogLevel logLevel = DwLogLevel.info,
    int statusCallbackIntervalMs = 1000,
    String? proxy,
    String? proxyUsername,
    String? proxyPassword,
    List<String>? trackers,
    int downloadRateLimit = 0,
    int uploadRateLimit = 0,
    double seedRatioLimit = 0,
    String? workDir,
  }) {
    _clientId = clientId;

    // 限速单位为 B/s，0 = 不限；做种分享率 0 = 库内默认，负值 = 永久做种。
    final config = <String, dynamic>{
      'client_id': clientId,
      'default_parts': defaultParts,
      'max_retries': maxRetries,
      'max_concurrent': maxConcurrentDownloads,
      'log_level': logLevel.value,
      'status_callback_interval_ms': statusCallbackIntervalMs,
      'dl_rate_limit': downloadRateLimit,
      'ul_rate_limit': uploadRateLimit,
      'seed_ratio': seedRatioLimit,
    };
    if (proxy != null) config['proxy'] = proxy;
    if (proxyUsername != null) config['proxy_username'] = proxyUsername;
    if (proxyPassword != null) config['proxy_password'] = proxyPassword;
    if (trackers != null && trackers.isNotEmpty) {
      config['trackers'] = trackers;
    }
    if (workDir != null && workDir.isNotEmpty) {
      config['work_dir'] = workDir;
    }

    final result = _callAction(_inited ? _dwSetConfig : _dwInit, config);
    if (result.code == DwReason.none.value) {
      _inited = true;
    } else {
      // 输出 native 返回的错误信息，便于调试
      print(
        '[DW_ERROR] setConfig failed: code=${result.code} message=${result.message}',
      );
    }
    return result.code;
  }

  /// 销毁 Downloader
  static void destroy() {
    _dwDestroy?.call();
    _inited = false;
  }

  /// 流量闸门：由 App 层根据网络状态主动下发。
  ///
  /// networkType: 0=无网络, 1=WiFi, 2=移动数据
  /// 无网络时暂停所有下载与做种流量；有网络时恢复并唤醒调度。
  static void setNetworkType(int networkType) {
    if (_dwSetConfig == null) return;
    _callJson(_dwSetConfig!, jsonEncode({'network_type': networkType}));
  }

  // ========== 任务接口 ==========

  /// 包装操作类响应为兼容记录（count 恒 0，仅为保持既有调用方签名）
  static OperationResult _toResult(
    ({int code, String message, Map<String, dynamic>? data}) resp,
    TaskKey? key,
  ) => (
    count: 0,
    code: DwReason.fromValue(resp.code),
    message: resp.message,
    key: key,
  );

  /// 添加 HTTP 下载任务
  ///
  /// [url] 下载地址（同时作为 HTTP 任务识别键 natural_key）；[outputPath] 保存目录。
  ///
  /// 文件名不接受上层指定：库内以磁盘为唯一真相源判重定名，结果经进度回调回报。
  static OperationResult addTask({
    required String url,
    required String outputPath,
  }) {
    final key = TaskKey.http(url);
    final resp = _callAction(_dwAddTask, {
      ..._identity(key),
      'save_path': outputPath,
      'url': url,
    });
    return _toResult(resp, key);
  }

  /// 添加 BT 任务（磁力链接或 .torrent 文件）
  ///
  /// [infoHash] 任务识别键（磁力任务须先经 [parseMagnet] 解析得出，必填）。
  /// [magnetLink] / [torrentFile] 由库内保存用于断点续传兜底。
  /// [fileIndexes] 文件选择：空列表表示下载全部，非空表示指定文件。
  /// tracker 已下沉为 session 级配置（见 [setConfig]），本接口不再接收。
  static OperationResult addTorrentTask({
    required String infoHash,
    String? magnetLink,
    String? torrentFile,
    required String savePath,
    List<int>? fileIndexes,
  }) {
    if (infoHash.isEmpty) {
      return (
        count: 0,
        code: DwReason.invalidInput,
        message: 'info_hash 为空（磁力任务须先解析）',
        key: null,
      );
    }
    final key = TaskKey.bt(infoHash);
    final params = <String, dynamic>{
      ..._identity(key),
      'save_path': savePath,
      'info_hash': infoHash,
    };
    if (magnetLink != null) params['magnet_link'] = magnetLink;
    if (torrentFile != null) params['torrent_file'] = torrentFile;
    if (fileIndexes != null && fileIndexes.isNotEmpty) {
      params['file_indexes'] = fileIndexes;
    }
    final resp = _callAction(_dwAddTask, params);
    return _toResult(resp, key);
  }

  /// 暂停任务
  ///
  /// [key] 任务唯一键；协议由 `key.keyType` 决定（与 dw_protocol_t 同值）。
  static OperationResult pauseTask(TaskKey key) =>
      _toResult(_callAction(_dwPauseTask, _identity(key)), key);

  /// 恢复任务（HTTP / BT 共用）
  ///
  /// 续传语义已下沉到库内：仅需 [key]，库内按 key 回读全字段还原引擎参数
  /// 与 resume_data，无需再由上层重建参数结构。
  static OperationResult resumeTask(TaskKey key) =>
      _toResult(_callAction(_dwResumeTask, _identity(key)), key);

  /// 删除任务
  ///
  /// [key] 任务唯一键；协议由 `key.keyType` 决定。
  /// [deleteFiles] true=同步删除落盘文件（库内待引擎释放资源后异步执行一次）。
  static OperationResult deleteTask(TaskKey key, {bool deleteFiles = false}) {
    final params = _identity(key);
    if (deleteFiles) params['delete_files'] = true;
    return _toResult(_callAction(_dwDeleteTask, params), key);
  }

  // ========== 启动恢复 / 队列接口 ==========

  /// 获取全部任务记录（启动时一次性还原列表）
  ///
  /// 对应 dw_list_tasks：返回该 clientId 的 FileRecord 列表（含 HTTP / BT /
  /// 本地文件条目），由调用方按 [DwFileRecordData.taskProtocol] 分发构造
  /// 具体任务实例。数据来自库内 SQLite，无需引擎运行。
  static List<DwFileRecordData> listTasks() {
    if (_dwListTasks == null) return const [];
    final resp = _callJson(_dwListTasks!, jsonEncode({'client_id': _clientId}));
    final data = resp?['data'] as Map<String, dynamic>?;
    final tasks = data?['tasks'] as List? ?? const [];
    return tasks
        .map((t) => DwFileRecordData.fromJson(t as Map<String, dynamic>))
        .toList();
  }

  /// 设置任务的优先下载文件
  ///
  /// [key] 任务唯一键；[priorityFileIndexes] 优先下载的文件索引（空=取消优先）。
  /// 返回 0 表示成功。
  static int setTaskPriority(TaskKey key, List<int> priorityFileIndexes) =>
      _callAction(_dwSetTaskPriority, {
        ..._identity(key),
        'priority_file_indexes': priorityFileIndexes,
      }).code;

  // ========== BT 工具 ==========

  /// 磁力链接解析（仅解析，不创建任务）
  ///
  /// 返回 info_hash；解析失败返回 null。
  static String? parseMagnet(String magnet) {
    if (_dwParseMagnet == null) return null;
    final resp = _callJson(
      _dwParseMagnet!,
      jsonEncode({'magnet_link': magnet}),
    );
    if (resp?['code'] != 0) return null;
    return (resp!['data'] as Map<String, dynamic>?)?['info_hash'] as String?;
  }

  /// .torrent 文件解析（仅解析，不创建任务）
  ///
  /// 返回 info_hash 与文件清单（FileInfo JSON 列表）；解析失败返回 null。
  static ({String infoHash, List<DwFileInfoData> files})? parseTorrentFile(
    String path,
  ) {
    if (_dwParseTorrentFile == null) return null;
    final resp = _callJson(
      _dwParseTorrentFile!,
      jsonEncode({'torrent_file': path}),
    );
    if (resp?['code'] != 0) return null;
    final data = resp!['data'] as Map<String, dynamic>? ?? const {};
    final infoHash = data['info_hash'] as String? ?? '';
    if (infoHash.isEmpty) return null;
    final files = (data['files'] as List? ?? const [])
        .map((f) => DwFileInfoData.fromJson(f as Map<String, dynamic>))
        .toList();
    return (infoHash: infoHash, files: files);
  }

  /// 任务 key → 磁力链接（任务需已存在于 session；库内按 key 回读 info_hash）
  static String? infoHashToMagnet(TaskKey key) {
    if (_dwInfoHashToMagnet == null) return null;
    final resp = _callJson(_dwInfoHashToMagnet!, jsonEncode(_identity(key)));
    if (resp?['code'] != 0) return null;
    return (resp!['data'] as Map<String, dynamic>?)?['magnet_link'] as String?;
  }

  // ========== 边下边播（无当前调用方，按 JSON ABI 预留） ==========

  /// 获取文件内已下载字节区间（已合并连续段）
  ///
  /// [key] 任务唯一键；[fileIndex] 任务内文件索引（HTTP 恒 0）。
  static List<DwByteRangeData> getFileRanges(TaskKey key, int fileIndex) {
    if (_dwGetFileRanges == null) return const [];
    final resp = _callJson(
      _dwGetFileRanges!,
      jsonEncode({..._identity(key), 'file_index': fileIndex}),
    );
    if (resp?['code'] != 0) return const [];
    final ranges =
        (resp!['data'] as Map<String, dynamic>?)?['ranges'] as List? ??
        const [];
    return ranges.map((r) {
      final pair = r as List;
      return DwByteRangeData(
        start: (pair[0] as num).toInt(),
        end: (pair[1] as num).toInt(),
      );
    }).toList();
  }

  /// 查询任务指定文件的物理路径与总大小（边下边播代理用）
  ///
  /// HTTP 按任务记录推导（离线亦可返回）；BT 经引擎实时查询。
  static ({String path, int size})? getTaskFileInfo(
    TaskKey key,
    int fileIndex,
  ) {
    if (_dwGetTaskFileInfo == null) return null;
    final resp = _callJson(
      _dwGetTaskFileInfo!,
      jsonEncode({..._identity(key), 'file_index': fileIndex}),
    );
    if (resp?['code'] != 0) return null;
    final data = resp!['data'] as Map<String, dynamic>?;
    if (data == null) return null;
    return (
      path: data['path'] as String? ?? '',
      size: (data['size'] as num?)?.toInt() ?? -1,
    );
  }

  /// 保存播放进度（毫秒）到数据库
  ///
  /// [key] 任务唯一键；[fileIndex] 文件索引；[positionMs] 播放位置（毫秒）。
  /// 与下载协议无关，wrapper 只存不解释播放语义。
  static int setPlayPosition(TaskKey key, int fileIndex, int positionMs) =>
      _callAction(_dwSetPlayPosition, {
        ..._identity(key),
        'file_index': fileIndex,
        'position_ms': positionMs,
      }).code;

  /// 读取播放进度（毫秒），无记录返回 0
  static int getPlayPosition(TaskKey key, int fileIndex) {
    if (_dwGetPlayPosition == null) return 0;
    final resp = _callJson(
      _dwGetPlayPosition!,
      jsonEncode({..._identity(key), 'file_index': fileIndex}),
    );
    if (resp?['code'] != 0) return 0;
    return ((resp!['data'] as Map<String, dynamic>?)?['position_ms'] as num?)
            ?.toInt() ??
        0;
  }

  // ========== 本地文件浏览与管理 ==========

  /// 扫描本地文件：校验既有记录存在性 + 增量发现新文件/目录。
  ///
  /// 1. 校验既有本地文件条目：物理文件不存在则删除记录，经进度回调通知 App。
  /// 2. 扫描 [catalogPaths] 目录集合，将未登记的条目注册为本地文件条目。
  /// 返回本次新增的记录数量。
  static int scanLocalFile(List<String> catalogPaths) {
    if (_dwScanLocalFile == null || catalogPaths.isEmpty) return 0;
    final resp = _callJson(
      _dwScanLocalFile!,
      jsonEncode({'client_id': _clientId, 'catalog_paths': catalogPaths}),
    );
    if (resp?['code'] != 0) return 0;
    return ((resp!['data'] as Map<String, dynamic>?)?['affected_count'] as num?)
            ?.toInt() ??
        0;
  }
}
