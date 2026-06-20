import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'package:download_app/task_status.dart';
import 'http_download_task.dart';

// 通用枚举（DwTaskStatus / DwReason / DwLogLevel）已统一迁移至 task_status.dart，
// 与 libcurl_wrapper 的 C ABI 枚举一一对应。

// ========== 结构体定义 ==========

/// 分片状态（与 tw_part_state_t 对应）
base class TwPartState extends Struct {
  @Int32()
  external int index;

  @Int64()
  external int start;

  @Int64()
  external int end;

  @Int64()
  external int size;

  @Int64()
  external int done;

  @Double()
  external double progress;

  @Double()
  external double speed;

  @Int32()
  external int status;

  @Int32()
  external int reason;
}

/// 进度回调 payload（与 tw_progress_t 对应）
base class TwProgress extends Struct {
  external Pointer<Utf8> url;
  external Pointer<Utf8> traceId;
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
  external int taskStatus;

  @Int32()
  external int supportRange;

  external Pointer<Utf8> etag;
  external Pointer<Utf8> lastModified;

  @Int32()
  external int probing;

  @Int64()
  external int savedAtUnixMs;

  @Int32()
  external int reason;

  external Pointer<Utf8> message;
  external Pointer<TwPartState> partStates;

  @Int32()
  external int partCount;
}

/// 同步返回结果（与 tw_submit_result_t 对应）
base class TwSubmitResult extends Struct {
  external Pointer<Utf8> url;

  @Int32()
  external int code;

  external Pointer<Utf8> message;
}

/// Downloader 配置（与 tw_config_t 对应）
base class TwConfig extends Struct {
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

  @Int32()
  external int maxConcurrentConnections;

  @Int32()
  external int statusCallbackIntervalMs;

  @Int32()
  external int logLevel;
}

// ========== 回调类型定义 ==========

/// 进度回调 Native 签名
typedef TwProgressCallbackNative = Void Function(Pointer<TwProgress> progress);

/// 日志回调 Native 签名（与 C 头文件 tw_log_cb 一一对应）
typedef TwLogCallbackNative =
    Void Function(
      Int32 level, // tw_log_level_t: 0=DEBUG 1=INFO 2=ERROR
      Pointer<Utf8> message,
      Pointer<Utf8> traceId,
      Int64 timestampUnixMs,
    );

// ========== FFI 绑定类 ==========

/// Download Wrapper FFI 绑定
///
/// 封装 download_wrapper.dylib 的 FFI 绑定（纯 C ABI）。
/// 全局单例模式，无需持有句柄。
class DownloadWrapperBinding {
  static DynamicLibrary? _lib;

  // ========== 函数指针 ==========

  static int Function(Pointer<TwConfig> cfg)? _twDownloaderSetConfig;
  // ignore: unused_field
  static int Function()? _twDownloaderEnsureRunning; // 预留：可手动检查运行状态
  // ignore: unused_field
  static int Function(Pointer<TwConfig> cfg)? _twDownloaderInit; // 已废弃，保留兼容
  static void Function()? _twDownloaderDestroy;
  static void Function(Pointer<NativeFunction<TwProgressCallbackNative>> cb)?
  _twDownloaderSetProgressCallback;
  static void Function(Pointer<NativeFunction<TwLogCallbackNative>> cb)?
  _twDownloaderSetLogCallback;
  static int Function(
    Pointer<TwProgress> tasks,
    int n,
    Pointer<TwSubmitResult> outResults,
  )?
  _twDownloaderAddTasks;
  static int Function(
    Pointer<Pointer<Utf8>> urls,
    int n,
    Pointer<TwSubmitResult> outResults,
  )?
  _twDownloaderPauseTasks;
  static int Function(
    Pointer<Pointer<Utf8>> urls,
    int n,
    Pointer<TwSubmitResult> outResults,
  )?
  _twDownloaderDeleteTasks;
  static void Function(Pointer<TwSubmitResult> results, int n)?
  _twSubmitResultsRelease;

  // 进度回调 Dart 层缓存
  static void Function(HttpDownloadTask progress)? _progressCallbackDart;

  /// 初始化库
  ///
  /// 支持重复调用（库已加载时直接返回）。
  ///
  /// 平台对应库文件：
  /// - macOS / iOS  : `DynamicLibrary.process()`（静态链接）
  /// - Android / Linux : `download_wrapper.so`
  /// - Windows      : `download_wrapper.dll`
  static void initialize() {
    if (_lib != null) return;

    if (Platform.isMacOS || Platform.isIOS) {
      _lib = DynamicLibrary.process();
    } else if (Platform.isAndroid || Platform.isLinux) {
      _lib = DynamicLibrary.open('download_wrapper.so');
    } else if (Platform.isWindows) {
      _lib = DynamicLibrary.open('download_wrapper.dll');
    } else {
      throw UnsupportedError(
        'Unsupported platform: ${Platform.operatingSystem}',
      );
    }

    _bindFunctions();
  }

  static void _bindFunctions() {
    _twDownloaderSetConfig = _lib!
        .lookupFunction<
          Int32 Function(Pointer<TwConfig>),
          int Function(Pointer<TwConfig>)
        >('tw_downloader_set_config');

    _twDownloaderEnsureRunning = _lib!
        .lookupFunction<Int32 Function(), int Function()>(
          'tw_downloader_ensure_running',
        );

    _twDownloaderInit = _lib!
        .lookupFunction<
          Int32 Function(Pointer<TwConfig>),
          int Function(Pointer<TwConfig>)
        >('tw_downloader_init');

    _twDownloaderDestroy = _lib!
        .lookupFunction<Void Function(), void Function()>(
          'tw_downloader_destroy',
        );

    _twDownloaderSetProgressCallback = _lib!
        .lookupFunction<
          Void Function(Pointer<NativeFunction<TwProgressCallbackNative>>),
          void Function(Pointer<NativeFunction<TwProgressCallbackNative>>)
        >('tw_downloader_set_progress_callback');

    _twDownloaderSetLogCallback = _lib!
        .lookupFunction<
          Void Function(Pointer<NativeFunction<TwLogCallbackNative>>),
          void Function(Pointer<NativeFunction<TwLogCallbackNative>>)
        >('tw_downloader_set_log_callback');

    _twDownloaderAddTasks = _lib!
        .lookupFunction<
          Int32 Function(Pointer<TwProgress>, Int32, Pointer<TwSubmitResult>),
          int Function(Pointer<TwProgress>, int, Pointer<TwSubmitResult>)
        >('tw_downloader_add_tasks');

    _twDownloaderPauseTasks = _lib!
        .lookupFunction<
          Int32 Function(
            Pointer<Pointer<Utf8>>,
            Int32,
            Pointer<TwSubmitResult>,
          ),
          int Function(Pointer<Pointer<Utf8>>, int, Pointer<TwSubmitResult>)
        >('tw_downloader_pause_tasks');

    _twDownloaderDeleteTasks = _lib!
        .lookupFunction<
          Int32 Function(
            Pointer<Pointer<Utf8>>,
            Int32,
            Pointer<TwSubmitResult>,
          ),
          int Function(Pointer<Pointer<Utf8>>, int, Pointer<TwSubmitResult>)
        >('tw_downloader_delete_tasks');

    _twSubmitResultsRelease = _lib!
        .lookupFunction<
          Void Function(Pointer<TwSubmitResult>, Int32),
          void Function(Pointer<TwSubmitResult>, int)
        >('tw_submit_results_release');
  }

  // ========== 生命周期 ==========

  /// 配置 Downloader
  static int setConfig({
    int defaultParts = 4,
    int maxRetries = 10,
    DwLogLevel logLevel = DwLogLevel.info,
    int statusCallbackIntervalMs = 1000,
    String? proxy,
    String? proxyUsername,
    String? proxyPassword,
  }) {
    final cfg = calloc<TwConfig>();
    cfg.ref.defaultParts = defaultParts;
    cfg.ref.maxRetries = maxRetries;
    cfg.ref.logLevel = logLevel.value;
    cfg.ref.statusCallbackIntervalMs = statusCallbackIntervalMs;

    if (proxy != null) {
      cfg.ref.proxy = proxy.toNativeUtf8();
    } else {
      cfg.ref.proxy = nullptr;
    }
    if (proxyUsername != null) {
      cfg.ref.proxyUsername = proxyUsername.toNativeUtf8();
    } else {
      cfg.ref.proxyUsername = nullptr;
    }
    if (proxyPassword != null) {
      cfg.ref.proxyPassword = proxyPassword.toNativeUtf8();
    } else {
      cfg.ref.proxyPassword = nullptr;
    }

    // 其他字段使用默认值（0/NULL 由库内填充）
    cfg.ref.connectTimeoutSeconds = 0;
    cfg.ref.requestTimeoutSeconds = 0;
    cfg.ref.lowSpeedLimitBps = 0;
    cfg.ref.lowSpeedTime = 0;
    cfg.ref.maxRedirect = 0;
    cfg.ref.userAgent = nullptr;
    cfg.ref.verifySsl = 0;
    cfg.ref.caBundle = nullptr;
    cfg.ref.minSizeForSplit = 0;
    cfg.ref.maxConcurrentConnections = 0;

    final result = _twDownloaderSetConfig!(cfg);

    // 释放分配的字符串
    if (cfg.ref.proxy.address != 0) calloc.free(cfg.ref.proxy);
    if (cfg.ref.proxyUsername.address != 0) calloc.free(cfg.ref.proxyUsername);
    if (cfg.ref.proxyPassword.address != 0) calloc.free(cfg.ref.proxyPassword);
    calloc.free(cfg);

    return result;
  }

  /// 销毁 Downloader
  static void destroy() {
    _twDownloaderDestroy?.call();
  }

  // ========== 回调注册 ==========

  /// 设置进度回调
  static void setProgressCallback(
    void Function(HttpDownloadTask progress)? callback,
  ) {
    _progressCallbackDart = callback;
    if (callback != null) {
      _twDownloaderSetProgressCallback!(
        Pointer.fromFunction<TwProgressCallbackNative>(_nativeProgressCallback),
      );
    } else {
      _twDownloaderSetProgressCallback!(nullptr);
    }
  }

  /// Native 进度回调桥接
  static void _nativeProgressCallback(Pointer<TwProgress> progressPtr) {
    if (_progressCallbackDart == null) return;
    if (progressPtr.address == 0) return;

    final progress = HttpDownloadTask.fromStruct(progressPtr.ref);
    _progressCallbackDart!(progress);
  }

  /// 设置日志回调
  ///
  /// [callback] 参数说明：
  /// - `level`     ：日志级别（[DwLogLevel]）
  /// - `message`   ：已由库内格式化的日志行（含时间戳 / 级别 / 文件位置）
  /// - `traceId`   ：任务追踪 ID
  /// - `timestamp` ：日志生成时刻（Unix 毫秒）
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
      _twDownloaderSetLogCallback!(
        Pointer.fromFunction<TwLogCallbackNative>(_nativeLogCallback),
      );
    } else {
      _logCallbackDart = null;
      _twDownloaderSetLogCallback!(nullptr);
    }
  }

  static void Function(
    DwLogLevel level,
    String message,
    String traceId,
    int timestamp,
  )?
  _logCallbackDart;

  /// Native 日志回调桥接
  static void _nativeLogCallback(
    int level,
    Pointer<Utf8> message,
    Pointer<Utf8> traceId,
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
  /// [url] 下载地址
  /// [outputPath] 保存目录（不含文件名）
  /// [filename] 目标文件名（可选，为空则由库自动推断）
  /// [traceId] 追踪 ID
  ///
  /// 返回 (成功数, 错误码, 错误消息)
  static ({int count, DwReason code, String message}) addTask({
    required String url,
    required String outputPath,
    String? filename,
    String? traceId,
  }) {
    final taskPtr = calloc<TwProgress>();
    taskPtr.ref.url = url.toNativeUtf8();
    taskPtr.ref.outputPath = outputPath.toNativeUtf8();
    taskPtr.ref.filename = filename != null ? filename.toNativeUtf8() : nullptr;
    taskPtr.ref.traceId = traceId != null
        ? traceId.toNativeUtf8()
        : ''.toNativeUtf8();
    taskPtr.ref.probing = 1; // 需要探测

    final resultPtr = calloc<TwSubmitResult>();

    final rc = _twDownloaderAddTasks!(taskPtr, 1, resultPtr);

    final code = DwReason.fromValue(resultPtr.ref.code);
    final msg = resultPtr.ref.message.address != 0
        ? resultPtr.ref.message.toDartString()
        : '';

    // 释放
    _twSubmitResultsRelease!(resultPtr, 1);
    calloc.free(taskPtr.ref.url.cast<Utf8>());
    calloc.free(taskPtr.ref.outputPath.cast<Utf8>());
    if (taskPtr.ref.filename.address != 0) {
      calloc.free(taskPtr.ref.filename.cast<Utf8>());
    }
    calloc.free(taskPtr.ref.traceId.cast<Utf8>());
    calloc.free(taskPtr);
    calloc.free(resultPtr);

    return (count: rc, code: code, message: msg);
  }

  /// 暂停任务
  ///
  /// [url] 任务的 URL（作为幂等键）
  /// 返回 (成功数, 错误码, 错误消息)
  static ({int count, DwReason code, String message}) pauseTask(String url) {
    final urlsPtr = calloc<Pointer<Utf8>>();
    urlsPtr[0] = url.toNativeUtf8();

    final resultPtr = calloc<TwSubmitResult>();

    final rc = _twDownloaderPauseTasks!(urlsPtr, 1, resultPtr);

    final code = DwReason.fromValue(resultPtr.ref.code);
    final msg = resultPtr.ref.message.address != 0
        ? resultPtr.ref.message.toDartString()
        : '';

    _twSubmitResultsRelease!(resultPtr, 1);
    calloc.free(urlsPtr[0]);
    calloc.free(urlsPtr);
    calloc.free(resultPtr);

    return (count: rc, code: code, message: msg);
  }

  /// 删除任务
  ///
  /// [url] 任务的 URL（作为幂等键）
  static ({int count, DwReason code, String message}) deleteTask(String url) {
    final urlsPtr = calloc<Pointer<Utf8>>();
    urlsPtr[0] = url.toNativeUtf8();

    final resultPtr = calloc<TwSubmitResult>();

    final rc = _twDownloaderDeleteTasks!(urlsPtr, 1, resultPtr);

    final code = DwReason.fromValue(resultPtr.ref.code);
    final msg = resultPtr.ref.message.address != 0
        ? resultPtr.ref.message.toDartString()
        : '';

    _twSubmitResultsRelease!(resultPtr, 1);
    calloc.free(urlsPtr[0]);
    calloc.free(urlsPtr);
    calloc.free(resultPtr);

    return (count: rc, code: code, message: msg);
  }
}
