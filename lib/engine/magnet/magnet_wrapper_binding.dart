import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

// ========== 枚举定义 ==========

/// 日志级别枚举（与 tw_log_level_t 对应）
class TwLogLevel {
  static const int info = 0;
  static const int error = 1;
}

/// 任务状态枚举（与 tw_task_status_t 对应）
class TwTaskStatus {
  /// 下载中（含获取元数据、校验、下载数据阶段）
  static const int downloading = 0;

  /// 解析中（正在获取元数据，磁力链接阶段）
  static const int parsing = 1;

  /// 已暂停（用户主动暂停）
  static const int paused = 2;

  /// 已完成
  static const int completed = 3;

  /// 错误（任务发生错误）
  static const int error = 4;
}

/// 事件类型枚举（与 tw_alert_type_t 对应，使用 libtorrent 原始值）
class TwAlertType {
  /// Peer连接事件
  static const int peerConnect = 23;

  /// Peer断开连接事件
  static const int peerDisconnected = 24;

  /// 恢复数据校验完成事件
  static const int torrentChecked = 25;

  /// 完成事件
  static const int finished = 26;

  /// 片段完成事件
  static const int pieceFinished = 27;

  /// 保存恢复数据事件
  static const int saveResumeData = 37;

  /// 暂停事件
  static const int paused = 39;

  /// 恢复事件
  static const int resumed = 40;

  /// 元数据接收失败事件
  static const int metadataFailed = 44;

  /// 元数据接收成功事件
  static const int metadataReceived = 45;

  /// 错误事件
  static const int alertError = 64;

  /// 状态更新事件
  static const int stateUpdate = 68;

  /// 接收请求事件（peer索要数据）
  static const int incomingRequest = 84;

  /// 块上传事件
  static const int blockUploaded = 94;

  /// Peer日志事件
  static const int peerLog = 95;
}

// ========== 结构体定义 ==========

/// 任务文件信息（与 tw_task_file_info_t 对应）
base class TwTaskFileInfo extends Struct {
  @Int32()
  external int index;
  external Pointer<Utf8> name;
  @Int64()
  external int size;
}

/// 任务状态信息（与 tw_task_state_info_t 对应）
base class TwTaskStateInfo extends Struct {
  external Pointer<Utf8> name;
  external Pointer<Utf8> infoHash;
  @Int32()
  external int downloadRate;
  @Int32()
  external int uploadRate;
  @Int64()
  external int totalWanted;
  @Int64()
  external int totalWantedDone;
  @Int64()
  external int totalUpload;
  @Float()
  external double progress;
  @Int32()
  external int taskStatus;
  @Int32()
  external int isSeeding;
  @Int32()
  external int state;
  external Pointer<Utf8> errorMessage;
  @Int32()
  external int fileCount;
  external Pointer<TwTaskFileInfo> files;
}

/// 事件数据（与 tw_alert_data_t 对应）
base class TwAlertData extends Struct {
  @Int32()
  external int alertType;
  external Pointer<Utf8> infoHash;
  external Pointer<Uint8> resumeData;
  @IntPtr()
  external int resumeDataSize;
  external Pointer<Utf8> errorMessage;
  external Pointer<Utf8> address;
  external Pointer<Utf8> peerId;
  external Pointer<Utf8> logMessage;
  external Pointer<TwTaskStateInfo> taskStateInfos;
  @Int32()
  external int taskStateInfoCount;
  @Int32()
  external int pieceIndex;
  @Int64()
  external int time;
}

/// 事件集合（与 tw_alert_list_t 对应）
base class TwAlertList extends Struct {
  external Pointer<TwAlertData> items;
  @Int32()
  external int count;
}

/// 添加任务参数（与 tw_task_params_t 对应）
base class TwTaskParams extends Struct {
  external Pointer<Utf8> savePath;
  external Pointer<Utf8> magnetLink;
  external Pointer<Utf8> infoHash;
  external Pointer<Utf8> torrentFile;
  external Pointer<Pointer<Utf8>> trackers;
  @Int32()
  external int trackerCount;
  external Pointer<Uint8> resumeData;
  @IntPtr()
  external int resumeDataSize;
  external Pointer<Int32> fileIndexes;
  @Int32()
  external int fileIndexSize;
  @Int32()
  external int autoStart;
}

// ========== 日志回调类型 ==========

/// 日志回调函数类型
typedef TwLogCallbackNative = Void Function(Int32 level, Pointer<Utf8> message);
typedef TwLogCallbackDart = void Function(int level, Pointer<Utf8> message);

// ========== Dart 封装类 ==========

/// 任务状态信息（Dart 封装，深拷贝）
class TaskStateInfo {
  final String? name;
  final String? infoHash;
  final int downloadRate;
  final int uploadRate;
  final int totalWanted;
  final int totalWantedDone;
  final int totalUpload;
  final double progress;
  final int taskStatus;
  final int isSeeding;
  final int state;
  final String? errorMessage;
  final List<FileInfo> files;

  TaskStateInfo({
    this.name,
    this.infoHash,
    required this.downloadRate,
    required this.uploadRate,
    required this.totalWanted,
    required this.totalWantedDone,
    required this.totalUpload,
    required this.progress,
    required this.taskStatus,
    required this.isSeeding,
    required this.state,
    this.errorMessage,
    this.files = const [],
  });

  /// 从 C 端结构体深拷贝
  factory TaskStateInfo.fromStruct(TwTaskStateInfo info) {
    final files = <FileInfo>[];
    if (info.files.address != 0 && info.fileCount > 0) {
      for (int i = 0; i < info.fileCount; i++) {
        final file = info.files[i];
        files.add(
          FileInfo(
            index: file.index,
            name: file.name.address != 0 ? file.name.toDartString() : null,
            size: file.size,
          ),
        );
      }
    }
    return TaskStateInfo(
      name: info.name.address != 0 ? info.name.toDartString() : null,
      infoHash: info.infoHash.address != 0
          ? info.infoHash.toDartString()
          : null,
      downloadRate: info.downloadRate,
      uploadRate: info.uploadRate,
      totalWanted: info.totalWanted,
      totalWantedDone: info.totalWantedDone,
      totalUpload: info.totalUpload,
      progress: info.progress,
      taskStatus: info.taskStatus,
      isSeeding: info.isSeeding,
      state: info.state,
      errorMessage: info.errorMessage.address != 0
          ? info.errorMessage.toDartString()
          : null,
      files: files,
    );
  }

  @override
  String toString() {
    return 'TaskStateInfo(name: $name, infoHash: $infoHash, progress: $progress, taskStatus: $taskStatus)';
  }
}

/// 文件信息
class FileInfo {
  final int index;
  final String? name;
  final int size;

  FileInfo({required this.index, this.name, required this.size});

  @override
  String toString() => 'FileInfo(index: $index, name: $name, size: $size)';
}

/// Alert 事件（Dart 封装，深拷贝）
class TwAlert {
  final int alertType;
  final String? infoHash;
  final Uint8List? resumeData;
  final String? errorMessage;
  final String? address;
  final String? peerId;
  final String? logMessage;
  final List<TaskStateInfo> taskStateInfos;
  final int pieceIndex;
  final int time;

  TwAlert({
    required this.alertType,
    this.infoHash,
    this.resumeData,
    this.errorMessage,
    this.address,
    this.peerId,
    this.logMessage,
    this.taskStateInfos = const [],
    required this.pieceIndex,
    required this.time,
  });

  /// 从 C 端结构体深拷贝
  factory TwAlert.fromStruct(TwAlertData data) {
    final taskStateInfos = <TaskStateInfo>[];
    if (data.taskStateInfos.address != 0 && data.taskStateInfoCount > 0) {
      for (int i = 0; i < data.taskStateInfoCount; i++) {
        taskStateInfos.add(TaskStateInfo.fromStruct(data.taskStateInfos[i]));
      }
    }

    Uint8List? resumeData;
    if (data.resumeData.address != 0 && data.resumeDataSize > 0) {
      resumeData = Uint8List(data.resumeDataSize);
      for (int i = 0; i < data.resumeDataSize; i++) {
        resumeData[i] = data.resumeData[i];
      }
    }

    return TwAlert(
      alertType: data.alertType,
      infoHash: data.infoHash.address != 0
          ? data.infoHash.toDartString()
          : null,
      resumeData: resumeData,
      errorMessage: data.errorMessage.address != 0
          ? data.errorMessage.toDartString()
          : null,
      address: data.address.address != 0 ? data.address.toDartString() : null,
      peerId: data.peerId.address != 0 ? data.peerId.toDartString() : null,
      logMessage: data.logMessage.address != 0
          ? data.logMessage.toDartString()
          : null,
      taskStateInfos: taskStateInfos,
      pieceIndex: data.pieceIndex,
      time: data.time,
    );
  }

  /// 是否为完成事件
  bool get isFinished => alertType == TwAlertType.finished;

  /// 是否为错误事件
  bool get isError => alertType == TwAlertType.alertError;

  /// 是否为暂停事件
  bool get isPaused => alertType == TwAlertType.paused;

  /// 是否为恢复事件
  bool get isResumed => alertType == TwAlertType.resumed;

  /// 是否为状态更新事件
  bool get isStateUpdate => alertType == TwAlertType.stateUpdate;

  /// 是否为保存恢复数据事件
  bool get isSaveResumeData => alertType == TwAlertType.saveResumeData;

  @override
  String toString() {
    return 'TwAlert(type: $alertType, infoHash: $infoHash)';
  }
}

/// 添加任务参数（Dart 封装）
class TaskParams {
  final String? savePath;
  final String? magnetLink;
  final String? infoHash;
  final String? torrentFile;
  final List<String>? trackers;
  final Uint8List? resumeData;
  final List<int>? fileIndexes;
  final bool autoStart;

  TaskParams({
    this.savePath,
    this.magnetLink,
    this.infoHash,
    this.torrentFile,
    this.trackers,
    this.resumeData,
    this.fileIndexes,
    this.autoStart = false,
  });
}

// ========== FFI 绑定类 ==========

/// Torrent Wrapper FFI 绑定
///
/// 封装 libtorrent_wrapper_c 动态库的 FFI 绑定。
/// 调用层无需持有 session 和 handle 指针，通过 infoHash 标识任务。
class MagnetWrapperBinding {
  static DynamicLibrary? _lib;

  // ========== 函数指针 ==========

  // Session 管理
  static int Function(
    int port,
    Pointer<NativeFunction<TwLogCallbackNative>> logCallback,
  )?
  _twInit;
  static int Function()? _twSessionDestroy;

  // 任务管理
  static Pointer<Utf8> Function(Pointer<TwTaskParams> params)? _twTaskAdd;
  static Pointer<Utf8> Function(Pointer<TwTaskParams> params)? _twTaskSeed;
  static int Function(Pointer<Utf8> infoHash)? _twTaskPause;
  static int Function(Pointer<Utf8> infoHash)? _twTaskResume;
  static int Function(
    Pointer<Utf8> infoHash,
    Pointer<Pointer<Utf8>> peers,
    int peerCount,
  )?
  _twAddPeers;
  static int Function(Pointer<Utf8> infoHash)? _twTaskRemove;
  static Pointer<TwTaskStateInfo> Function(Pointer<Utf8> infoHash)?
  _twTaskGetStatus;
  static void Function(Pointer<TwTaskStateInfo> info)? _twTaskStateInfoFree;

  // 事件获取
  static Pointer<TwAlertList> Function()? _twGetAlerts;
  static void Function(Pointer<TwAlertList> list)? _twAlertListFree;

  // InfoHash 解析
  static Pointer<Utf8> Function(Pointer<Utf8> magnetLink)?
  _twMagnetLinkToInfoHash;
  static Pointer<Utf8> Function(Pointer<Utf8> filePath)?
  _twTorrentFileToInfoHash;

  // 磁力链接获取
  static Pointer<Utf8> Function(Pointer<Utf8> infoHash)? _twTaskGetMagnetLink;

  // 内存释放
  static void Function(Pointer<Void> ptr)? _twFree;

  // 日志回调
  static void Function(
    Pointer<NativeFunction<TwLogCallbackNative>> logCallback,
  )?
  _twSetLogCallback;

  // 全局日志回调缓存
  static TwLogCallbackDart? _logCallbackDart;

  /// 初始化库
  ///
  /// 支持重复调用（库已加载时直接返回）。
  ///
  /// 平台对应库文件：
  /// - macOS / iOS  : `DynamicLibrary.process()`（静态链接）
  /// - Android / Linux : `libtorrent_wrapper_c.so`
  /// - Windows      : `libtorrent_wrapper_c.dll`
  static void initialize() {
    if (_lib != null) return;

    if (Platform.isMacOS || Platform.isIOS) {
      _lib = DynamicLibrary.process();
    } else if (Platform.isAndroid || Platform.isLinux) {
      _lib = DynamicLibrary.open('libtorrent_wrapper_c.so');
    } else if (Platform.isWindows) {
      _lib = DynamicLibrary.open('libtorrent_wrapper_c.dll');
    } else {
      throw UnsupportedError(
        'Unsupported platform: ${Platform.operatingSystem}',
      );
    }

    _bindFunctions();
  }

  static void _bindFunctions() {
    // tw_init
    _twInit = _lib!
        .lookupFunction<
          Int32 Function(
            Int32 port,
            Pointer<NativeFunction<TwLogCallbackNative>> logCallback,
          ),
          int Function(
            int port,
            Pointer<NativeFunction<TwLogCallbackNative>> logCallback,
          )
        >('tw_init');

    // tw_session_destroy
    _twSessionDestroy = _lib!.lookupFunction<Int32 Function(), int Function()>(
      'tw_session_destroy',
    );

    // tw_task_add
    _twTaskAdd = _lib!
        .lookupFunction<
          Pointer<Utf8> Function(Pointer<TwTaskParams>),
          Pointer<Utf8> Function(Pointer<TwTaskParams>)
        >('tw_task_add');

    // tw_task_seed
    _twTaskSeed = _lib!
        .lookupFunction<
          Pointer<Utf8> Function(Pointer<TwTaskParams>),
          Pointer<Utf8> Function(Pointer<TwTaskParams>)
        >('tw_task_seed');

    // tw_task_pause
    _twTaskPause = _lib!
        .lookupFunction<
          Int32 Function(Pointer<Utf8>),
          int Function(Pointer<Utf8>)
        >('tw_task_pause');

    // tw_task_resume
    _twTaskResume = _lib!
        .lookupFunction<
          Int32 Function(Pointer<Utf8>),
          int Function(Pointer<Utf8>)
        >('tw_task_resume');

    // tw_add_peers
    _twAddPeers = _lib!
        .lookupFunction<
          Int32 Function(Pointer<Utf8>, Pointer<Pointer<Utf8>>, Int32),
          int Function(Pointer<Utf8>, Pointer<Pointer<Utf8>>, int)
        >('tw_add_peers');

    // tw_task_remove
    _twTaskRemove = _lib!
        .lookupFunction<
          Int32 Function(Pointer<Utf8>),
          int Function(Pointer<Utf8>)
        >('tw_task_remove');

    // tw_task_get_status
    _twTaskGetStatus = _lib!
        .lookupFunction<
          Pointer<TwTaskStateInfo> Function(Pointer<Utf8>),
          Pointer<TwTaskStateInfo> Function(Pointer<Utf8>)
        >('tw_task_get_status');

    // tw_task_state_info_free
    _twTaskStateInfoFree = _lib!
        .lookupFunction<
          Void Function(Pointer<TwTaskStateInfo>),
          void Function(Pointer<TwTaskStateInfo>)
        >('tw_task_state_info_free');

    // tw_get_alerts
    _twGetAlerts = _lib!
        .lookupFunction<
          Pointer<TwAlertList> Function(),
          Pointer<TwAlertList> Function()
        >('tw_get_alerts');

    // tw_alert_list_free
    _twAlertListFree = _lib!
        .lookupFunction<
          Void Function(Pointer<TwAlertList>),
          void Function(Pointer<TwAlertList>)
        >('tw_alert_list_free');

    // tw_set_log_callback
    _twSetLogCallback = _lib!
        .lookupFunction<
          Void Function(Pointer<NativeFunction<TwLogCallbackNative>>),
          void Function(Pointer<NativeFunction<TwLogCallbackNative>>)
        >('tw_set_log_callback');

    // tw_magnet_link_to_info_hash
    _twMagnetLinkToInfoHash = _lib!
        .lookupFunction<
          Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)
        >('tw_magnet_link_to_info_hash');

    // tw_torrent_file_to_info_hash
    _twTorrentFileToInfoHash = _lib!
        .lookupFunction<
          Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)
        >('tw_torrent_file_to_info_hash');

    // tw_info_hash_to_magnet_link
    _twTaskGetMagnetLink = _lib!
        .lookupFunction<
          Pointer<Utf8> Function(Pointer<Utf8>),
          Pointer<Utf8> Function(Pointer<Utf8>)
        >('tw_info_hash_to_magnet_link');

    // tw_free
    _twFree = _lib!
        .lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)
        >('tw_free');
  }

  // ========== Session 管理 ==========

  /// 初始化包装器（全局单例），创建 session 并校验有效性。
  ///
  /// 参数 [port] 监听端口，0=随机
  /// 参数 [logCallback] 日志回调函数，可为 null
  ///
  /// 返回成功返回实际监听端口（>0），失败返回 0
  static int init({
    int port = 0,
    void Function(int level, String message)? logCallback,
  }) {
    if (_lib == null) initialize();

    Pointer<NativeFunction<TwLogCallbackNative>> callbackPtr = nullptr;
    if (logCallback != null) {
      _logCallbackDart = (int level, Pointer<Utf8> message) {
        logCallback(level, message.toDartString());
      };
      callbackPtr = Pointer.fromFunction(_logCallbackNative);
    }

    return _twInit!(port, callbackPtr);
  }

  /// Native 日志回调入口
  static void _logCallbackNative(int level, Pointer<Utf8> message) {
    _logCallbackDart?.call(level, message);
  }

  /// 销毁 session，释放所有缓存的 handle 及相关资源。
  ///
  /// 返回 1=成功，0=失败
  static int sessionDestroy() {
    return _twSessionDestroy?.call() ?? 0;
  }

  /// 动态更新日志回调函数
  ///
  /// 参数 [logCallback] 新的日志回调函数，传入 null 时日志将打印到控制台
  static void setLogCallback(
    void Function(int level, String message)? logCallback,
  ) {
    if (_lib == null) initialize();

    Pointer<NativeFunction<TwLogCallbackNative>> callbackPtr = nullptr;
    if (logCallback != null) {
      _logCallbackDart = (int level, Pointer<Utf8> message) {
        logCallback(level, message.toDartString());
      };
      callbackPtr = Pointer.fromFunction(_logCallbackNative);
    }

    _twSetLogCallback?.call(callbackPtr);
  }

  // ========== InfoHash 解析 ==========

  /// 从 magnet 链接解析 infoHash
  ///
  /// 参数 [magnetLink] magnet 链接
  ///
  /// 返回 infoHash 字符串，失败返回 null
  /// 内部通过 tw_free 释放 C 层分配的内存
  static String? magnetLinkToInfoHash(String magnetLink) {
    if (_lib == null) initialize();

    final magnetLinkPtr = magnetLink.toNativeUtf8();
    try {
      final resultPtr = _twMagnetLinkToInfoHash!(magnetLinkPtr);
      if (resultPtr.address == 0) return null;

      final infoHash = resultPtr.toDartString();
      _twFree!(resultPtr.cast<Void>());
      return infoHash;
    } finally {
      calloc.free(magnetLinkPtr);
    }
  }

  /// 从 torrent 文件解析 infoHash
  ///
  /// 参数 [filePath] torrent 文件路径
  ///
  /// 返回 infoHash 字符串，失败返回 null
  /// 内部通过 tw_free 释放 C 层分配的内存
  static String? torrentFileToInfoHash(String filePath) {
    if (_lib == null) initialize();

    final filePathPtr = filePath.toNativeUtf8();
    try {
      final resultPtr = _twTorrentFileToInfoHash!(filePathPtr);
      if (resultPtr.address == 0) return null;

      final infoHash = resultPtr.toDartString();
      _twFree!(resultPtr.cast<Void>());
      return infoHash;
    } finally {
      calloc.free(filePathPtr);
    }
  }

  /// 通过 infoHash 获取任务的磁力链接
  ///
  /// 参数 [infoHash] 任务 infoHash
  ///
  /// 返回 magnet URI 字符串，失败返回 null
  /// 内部通过 tw_free 释放 C 层分配的内存
  static String? taskGetMagnetLink(String infoHash) {
    if (_lib == null) initialize();

    final infoHashPtr = infoHash.toNativeUtf8();
    try {
      final resultPtr = _twTaskGetMagnetLink!(infoHashPtr);
      if (resultPtr.address == 0) return null;

      final magnetLink = resultPtr.toDartString();
      _twFree!(resultPtr.cast<Void>());
      return magnetLink;
    } finally {
      calloc.free(infoHashPtr);
    }
  }

  // ========== 任务管理 ==========

  /// 添加任务
  ///
  /// 参数 [params] 添加参数
  ///
  /// 返回成功返回 infoHash 字符串，失败返回 null
  static String? taskAdd(TaskParams params) {
    return _taskAddInternal(params, isSeed: false);
  }

  /// 添加做种任务
  ///
  /// 参数 [params] 添加参数，必须包含 resume_data
  ///
  /// 返回成功返回 infoHash 字符串，失败返回 null
  static String? taskSeed(TaskParams params) {
    return _taskAddInternal(params, isSeed: true);
  }

  /// 内部任务添加方法
  static String? _taskAddInternal(TaskParams params, {required bool isSeed}) {
    if (_lib == null) initialize();

    final paramsPtr = calloc<TwTaskParams>();
    final savePathPtr = params.savePath != null
        ? params.savePath!.toNativeUtf8()
        : nullptr;
    Pointer<Utf8>? magnetLinkPtr;
    Pointer<Utf8>? infoHashPtr;
    Pointer<Utf8>? torrentFilePtr;
    Pointer<Pointer<Utf8>>? trackersPtr;
    Pointer<Uint8>? resumeDataPtr;
    Pointer<Int32>? fileIndexesPtr;

    try {
      paramsPtr.ref.savePath = savePathPtr;
      paramsPtr.ref.autoStart = params.autoStart ? 1 : 0;

      // 设置 magnetLink
      if (params.magnetLink != null && params.magnetLink!.isNotEmpty) {
        magnetLinkPtr = params.magnetLink!.toNativeUtf8();
        paramsPtr.ref.magnetLink = magnetLinkPtr;
      } else {
        paramsPtr.ref.magnetLink = nullptr;
      }

      // 设置 infoHash
      if (params.infoHash != null && params.infoHash!.isNotEmpty) {
        infoHashPtr = params.infoHash!.toNativeUtf8();
        paramsPtr.ref.infoHash = infoHashPtr;
      } else {
        paramsPtr.ref.infoHash = nullptr;
      }

      // 设置 torrentFile
      if (params.torrentFile != null && params.torrentFile!.isNotEmpty) {
        torrentFilePtr = params.torrentFile!.toNativeUtf8();
        paramsPtr.ref.torrentFile = torrentFilePtr;
      } else {
        paramsPtr.ref.torrentFile = nullptr;
      }

      // 设置 trackers
      if (params.trackers != null && params.trackers!.isNotEmpty) {
        trackersPtr = calloc<Pointer<Utf8>>(params.trackers!.length);
        for (int i = 0; i < params.trackers!.length; i++) {
          trackersPtr[i] = params.trackers![i].toNativeUtf8();
        }
        paramsPtr.ref.trackers = trackersPtr;
        paramsPtr.ref.trackerCount = params.trackers!.length;
      } else {
        paramsPtr.ref.trackers = nullptr;
        paramsPtr.ref.trackerCount = 0;
      }

      // 设置 resumeData
      if (params.resumeData != null && params.resumeData!.isNotEmpty) {
        resumeDataPtr = calloc<Uint8>(params.resumeData!.length);
        for (int i = 0; i < params.resumeData!.length; i++) {
          resumeDataPtr[i] = params.resumeData![i];
        }
        paramsPtr.ref.resumeData = resumeDataPtr;
        paramsPtr.ref.resumeDataSize = params.resumeData!.length;
      } else {
        paramsPtr.ref.resumeData = nullptr;
        paramsPtr.ref.resumeDataSize = 0;
      }

      // 设置 fileIndexes
      if (params.fileIndexes != null && params.fileIndexes!.isNotEmpty) {
        fileIndexesPtr = calloc<Int32>(params.fileIndexes!.length);
        for (int i = 0; i < params.fileIndexes!.length; i++) {
          fileIndexesPtr[i] = params.fileIndexes![i];
        }
        paramsPtr.ref.fileIndexes = fileIndexesPtr;
        paramsPtr.ref.fileIndexSize = params.fileIndexes!.length;
      } else {
        paramsPtr.ref.fileIndexes = nullptr;
        paramsPtr.ref.fileIndexSize = 0;
      }

      final resultPtr = isSeed
          ? _twTaskSeed!(paramsPtr)
          : _twTaskAdd!(paramsPtr);
      if (resultPtr.address == 0) return null;

      final infoHash = resultPtr.toDartString();
      _twFree!(resultPtr.cast<Void>());
      return infoHash;
    } finally {
      calloc.free(paramsPtr);
      calloc.free(savePathPtr);
      if (magnetLinkPtr != null) calloc.free(magnetLinkPtr);
      if (infoHashPtr != null) calloc.free(infoHashPtr);
      if (torrentFilePtr != null) calloc.free(torrentFilePtr);
      if (trackersPtr != null) {
        for (int i = 0; i < params.trackers!.length; i++) {
          calloc.free(trackersPtr[i]);
        }
        calloc.free(trackersPtr);
      }
      if (resumeDataPtr != null) calloc.free(resumeDataPtr);
      if (fileIndexesPtr != null) calloc.free(fileIndexesPtr);
    }
  }

  /// 暂停任务
  ///
  /// 参数 [infoHash] 任务 infoHash
  ///
  /// 返回 1=成功，0=失败
  static int taskPause(String infoHash) {
    if (_lib == null) initialize();

    final infoHashPtr = infoHash.toNativeUtf8();
    try {
      return _twTaskPause!(infoHashPtr);
    } finally {
      calloc.free(infoHashPtr);
    }
  }

  /// 恢复（继续）任务
  /// 解除 paused / upload_mode 状态，使任务进入正常下载流程
  ///
  /// 参数 [infoHash] 任务 infoHash
  ///
  /// 返回 1=成功，0=失败
  static int taskResume(String infoHash) {
    if (_lib == null) initialize();

    final infoHashPtr = infoHash.toNativeUtf8();
    try {
      return _twTaskResume!(infoHashPtr);
    } finally {
      calloc.free(infoHashPtr);
    }
  }

  /// 向任务添加 Peer 集合
  ///
  /// 参数 [infoHash] 任务 infoHash
  /// 参数 [peers] Peer 地址字符串列表，格式 "ip:port"
  ///
  /// 返回成功添加的 peer 数量，失败返回 0
  static int addPeers(String infoHash, List<String> peers) {
    if (_lib == null) initialize();
    if (peers.isEmpty) return 0;

    final infoHashPtr = infoHash.toNativeUtf8();
    final peersPtr = calloc<Pointer<Utf8>>(peers.length);

    try {
      for (int i = 0; i < peers.length; i++) {
        peersPtr[i] = peers[i].toNativeUtf8();
      }
      return _twAddPeers!(infoHashPtr, peersPtr, peers.length);
    } finally {
      calloc.free(infoHashPtr);
      for (int i = 0; i < peers.length; i++) {
        calloc.free(peersPtr[i]);
      }
      calloc.free(peersPtr);
    }
  }

  /// 删除任务，从 session 移除并清除缓存
  ///
  /// 参数 [infoHash] 任务 infoHash
  ///
  /// 返回 1=成功，0=失败
  static int taskRemove(String infoHash) {
    if (_lib == null) initialize();

    final infoHashPtr = infoHash.toNativeUtf8();
    try {
      return _twTaskRemove!(infoHashPtr);
    } finally {
      calloc.free(infoHashPtr);
    }
  }

  /// 获取任务状态信息
  ///
  /// 参数 [infoHash] 任务 infoHash
  ///
  /// 返回状态信息，失败返回 null
  static TaskStateInfo? taskGetStatus(String infoHash) {
    if (_lib == null) initialize();

    final infoHashPtr = infoHash.toNativeUtf8();
    try {
      final resultPtr = _twTaskGetStatus!(infoHashPtr);
      if (resultPtr.address == 0) return null;

      final info = TaskStateInfo.fromStruct(resultPtr.ref);
      _twTaskStateInfoFree!(resultPtr);
      return info;
    } finally {
      calloc.free(infoHashPtr);
    }
  }

  // ========== 事件获取 ==========

  /// 非阻塞地获取当前队列中所有待处理事件
  ///
  /// 返回事件列表，无事件返回空列表
  static List<TwAlert> getAlerts() {
    if (_lib == null) initialize();

    final listPtr = _twGetAlerts!();
    if (listPtr.address == 0) return [];

    final alerts = <TwAlert>[];
    final list = listPtr.ref;

    if (list.items.address != 0 && list.count > 0) {
      for (int i = 0; i < list.count; i++) {
        alerts.add(TwAlert.fromStruct(list.items[i]));
      }
    }

    _twAlertListFree!(listPtr);
    return alerts;
  }
}
