import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:ffi';
import 'dart:io';

import 'package:download_app/task_status.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import 'models/dw_result.dart';
import 'models/task_file.dart';
import 'models/task_snapshot.dart';

export 'models/dw_result.dart';
export 'models/task_file.dart';
export 'models/task_snapshot.dart';

/// Download Wrapper FFI 绑定（JSON ABI）
///
/// 与 download_wrapper 现行 C ABI 一一对应：
///   - 任务类接口统一为 `DW_API char *xxx(const char *params_json)`，
///     JSON 进、JSON 出，返回串经 release_memory 释放；
///   - 统一响应格式：成功时 code 为 0，data 可以是对象或数组，
///     失败 `{"code":<dw_reason_t>,"message":"..."}`；
///   - 进度回调 payload 为任务摘要 JSON（core/task.h）；
///   - 全局唯一 clientId 缓存于本绑定，所有接口自动携带。
///
/// 对象定义参照 download_wrapper：本文件中的 Dart 值对象字段与 C 端
/// JSON 序列化输出逐字段对应，禁止在 Dart 侧自创字段语义。

/// JSON 形态接口的统一 Native/Dart 签名：char *fn(const char *params_json)
typedef DwJsonCallNative = Pointer<Utf8> Function(Pointer<Utf8> paramsJson);
typedef DwJsonCallDart = Pointer<Utf8> Function(Pointer<Utf8> paramsJson);

/// 同步操作结果（对齐 C 端统一响应：code / message / data）
typedef OperationResult = ({int count, DwReason code, String message, TaskKey? key});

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

  /// 是否已调用过 init
  static bool _inited = false;

  // ========== 函数指针（全部对齐 C 端现行签名） ==========

  static Pointer<Utf8> Function()? _dwCreate;
  static DwJsonCallDart? _dwInit; // init(config_json)
  static void Function()? _dwDestroy; // destroy(void)
  static DwJsonCallDart? _dwSetConfig; // set_config(config_json)
  static DwJsonCallDart? _dwAddTask;
  static DwJsonCallDart? _dwPauseTask;
  static DwJsonCallDart? _dwResumeTask;
  static DwJsonCallDart? _dwSetFilePriority;
  static DwJsonCallDart? _dwDeleteTask;
  static DwJsonCallDart? _dwParseMagnet;
  static DwJsonCallDart? _dwParseTorrentFile;
  static DwJsonCallDart? _dwListTasks;
  static DwJsonCallDart? _dwGetTask;
  static DwJsonCallDart? _dwScanLocalFile;
  static DwJsonCallDart? _dwGetFiles;
  static DwJsonCallDart? _dwSavePlaybackProgress;
  static void Function(Pointer<Void> ptr)? _dwFree;
  static NativeCallable<DwProgressCallbackNative>? _progressCallable;
  static Pointer<Utf8> Function(Pointer<NativeFunction<DwProgressCallbackNative>>)? _dwSetProgressCallback;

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
      // Android：按进程 ABI 选择，真机和模拟器可以使用同一架构。
      Abi.androidArm64 => 'download-android-arm64.so',
      Abi.androidX64 => 'download-android-x64.so',
      _ => throw UnsupportedError('Unsupported ABI: ${Abi.current()}'),
    };

    debugPrint('[DownloadWrapper] libName=$libName');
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

  /// 绑定当前下载接口及可用的旧版扩展接口。
  static void _bindFunctions(DynamicLibrary lib) {
    DwJsonCallDart bindJson(String name) => lib.lookupFunction<DwJsonCallNative, DwJsonCallDart>(name);

    _dwCreate = lib.lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>('create');
    _dwInit = bindJson('init');
    _dwDestroy = lib.lookupFunction<Void Function(), void Function()>('destroy');
    _dwSetConfig = bindJson('set_config');
    _dwAddTask = bindJson('add_task');
    _dwPauseTask = bindJson('pause_task');
    _dwResumeTask = bindJson('resume_task');
    try {
      _dwSetFilePriority = bindJson('set_file_priority');
    } on ArgumentError {
      _dwSetFilePriority = null;
    }
    _dwDeleteTask = bindJson('delete_task');
    _dwParseMagnet = bindJson('parse_magnet');
    _dwParseTorrentFile = bindJson('parse_torrent_file');
    _dwListTasks = bindJson('list_tasks');
    _dwGetTask = bindJson('get_task');
    _dwScanLocalFile = bindJson('scan_local_file');
    try {
      _dwGetFiles = bindJson('get_files');
    } on ArgumentError {
      _dwGetFiles = null;
    }
    try {
      _dwSavePlaybackProgress = bindJson('save_playback_progress');
    } on ArgumentError {
      _dwSavePlaybackProgress = null;
    }
    _dwFree = lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('release_memory');
    _dwSetProgressCallback = lib
        .lookupFunction<
          Pointer<Utf8> Function(Pointer<NativeFunction<DwProgressCallbackNative>>),
          Pointer<Utf8> Function(Pointer<NativeFunction<DwProgressCallbackNative>>)
        >('set_progress_callback');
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
    final register = _dwSetProgressCallback;
    if (register == null) return;
    if (callback != null) {
      _progressCallable ??= NativeCallable<DwProgressCallbackNative>.listener(_onProgressPointer);
    }
    final response = register(callback == null ? nullptr : _progressCallable!.nativeFunction);
    _dwFree?.call(response.cast<Void>());
  }

  /// 进度回调入口（main isolate 上执行）
  ///
  /// C 端 emit_progress 用 strdup 堆分配，所有权交给 Dart 侧释放。
  /// 立即 toDartString 深拷贝 + release_memory 释放，再交给业务回调处理。
  static void _onProgressPointer(Pointer<Utf8> jsonPtr) {
    final json = _takeNativeString(jsonPtr);
    if (json != null) _progressCallback?.call(json);
  }

  // ========== 统一调用骨架 ==========

  static String? _takeNativeString(Pointer<Utf8> pointer) {
    if (pointer == nullptr) return null;
    try {
      return pointer.toDartString();
    } finally {
      _dwFree!(pointer.cast<Void>());
    }
  }

  /// 调用 JSON 形态接口：nativeUtf8 → 调用 → 解码 → release_memory
  ///
  /// 返回完整响应对象；C 端返回 NULL 时返回 null。
  static Map<String, dynamic>? _callJson(DwJsonCallDart fn, String input) {
    final p = input.toNativeUtf8();
    try {
      final response = _takeNativeString(fn(p));
      return response == null ? null : jsonDecode(response) as Map<String, dynamic>;
    } finally {
      calloc.free(p);
    }
  }

  static DwResult<T> _callResult<T>(DwJsonCallDart? fn, String input, T? Function(Object? raw) decodeData) {
    DwResult<T> failure(String message, {StackTrace? stackTrace}) {
      developer.log(message, name: 'DownloadWrapperBinding', level: 1000, stackTrace: stackTrace);
      return DwResult<T>(code: DwReason.error.value, message: message);
    }

    if (fn == null) {
      return failure('库未绑定');
    }
    try {
      final response = _callJson(fn, input);
      if (response == null) {
        return failure('库无响应');
      }
      final code = response['code'] as int;
      return DwResult<T>(
        code: code,
        message: response['message'] as String? ?? '',
        data: code == 0 ? decodeData(response['data']) : null,
      );
    } on FormatException catch (_, stackTrace) {
      return failure('原生响应格式无效', stackTrace: stackTrace);
    } on TypeError catch (_, stackTrace) {
      return failure('原生响应字段类型无效', stackTrace: stackTrace);
    } on RangeError catch (_, stackTrace) {
      return failure('原生响应字段超出范围', stackTrace: stackTrace);
    }
  }

  static DwResult<Map<String, dynamic>> _callAction(DwJsonCallDart? fn, Map<String, dynamic> params) =>
      _callResult(fn, jsonEncode(params), (raw) => raw as Map<String, dynamic>?);

  /// session 级 clientId：由 [setConfig] 写入，所有接口自动携带。
  static Map<String, dynamic>? _activeConfig;
  static int? _networkType;
  static String _clientId = '';

  /// 组装任务身份 JSON 字段（protocol / client_id / url 或 info_hash）
  static Map<String, dynamic> _identity(TaskKey key) => {
    'protocol': key.keyType,
    'client_id': _clientId,
    if (key.keyType == kKeyTypeHttp) 'url': key.naturalKey,
    if (key.keyType == kKeyTypeBt) 'info_hash': key.naturalKey,
  };

  // ========== 生命周期 ==========

  /// 配置并初始化 Downloader
  ///
  /// 首次调用执行 init（初始化引擎 + 应用配置），后续调用执行 set_config
  /// （热更新可变字段）。返回 0 表示成功。
  ///
  /// [clientId] 终端唯一标识，库内以此隔离多客户端任务；同时缓存到本绑定，
  /// 后续所有接口自动携带，调用方无需重复传入。
  /// [trackers] BT 自定义 Tracker 列表，空列表清除配置。
  /// [savePath] 默认保存目录；任务未指定 save_path 时回退到此值。
  ///
  /// JSON 字段名与 wrapper src/internal/config.h 的 from_json 一一对应。
  static int setConfig({
    required String clientId,
    int defaultParts = 4,
    int maxRetries = 10,
    int maxConcurrentDownloads = 5,
    DwLogLevel logLevel = DwLogLevel.info,
    String? proxy,
    String? proxyUsername,
    String? proxyPassword,
    String? btProxyType,
    String? btProxyHost,
    int? btProxyPort,
    List<String>? trackers,
    int downloadRateLimit = 0,
    int uploadRateLimit = 0,
    double seedRatioLimit = 0,
    String? workDir,
    String? savePath,
    Map<String, String>? pathReplacements,
  }) {
    // 限速单位为 B/s，0 = 不限；做种分享率 0 = 库内默认，负值 = 永久做种。
    final config = <String, dynamic>{
      'client_id': clientId,
      'default_parts': defaultParts,
      'bt_proxy_type': ?btProxyType,
      'bt_proxy_host': ?btProxyHost,
      'bt_proxy_port': ?btProxyPort,
      'max_retries': maxRetries,
      'max_concurrent_downloads': maxConcurrentDownloads,
      'log_level': logLevel.value,
      'dl_rate_limit': downloadRateLimit,
      'ul_rate_limit': uploadRateLimit,
      'seed_ratio': seedRatioLimit,
      if (_networkType case final int networkType) ...{
        'network_type': networkType,
        'allow_mobile_data': networkType == 2,
      },
    };
    if (proxy != null) config['proxy'] = proxy;
    if (proxyUsername != null) config['proxy_username'] = proxyUsername;
    if (proxyPassword != null) config['proxy_password'] = proxyPassword;
    if (trackers != null) {
      config['trackers'] = trackers;
    }
    if (workDir != null && workDir.isNotEmpty) {
      config['work_dir'] = workDir;
    }
    if (savePath != null && savePath.isNotEmpty) {
      config['save_path'] = savePath;
    }

    if (!_inited) {
      if (pathReplacements != null && pathReplacements.isNotEmpty) {
        config['path_replacements'] = pathReplacements;
      }
      final create = _dwCreate;
      if (create == null) return -1;
      final response = _takeNativeString(create());
      if (response == null) return -1;
      final Map<String, dynamic> result = jsonDecode(response) as Map<String, dynamic>;
      final code = (result['code'] as num?)?.toInt() ?? -1;
      if (code != DwReason.none.value) return code;
      if (_progressCallback != null) setProgressCallback(_progressCallback);
    }
    final DwResult<Map<String, dynamic>> result = _callAction(_inited ? _dwSetConfig : _dwInit, config);
    if (result.code == DwReason.none.value) {
      if (!_inited && result.data?['absolute_paths'] != true) {
        developer.log('Wrapper 版本过旧，缺少绝对路径支持', name: 'DownloadWrapperBinding');
        return -1;
      }
      config.remove('path_replacements');
      _inited = true;
      _clientId = clientId;
      _activeConfig = config;
    } else {
      // 输出 native 返回的错误信息，便于调试
      developer.log('配置下发失败: code=${result.code} message=${result.message}', name: 'DownloadWrapperBinding');
    }
    return result.code;
  }

  /// 销毁 Downloader
  static void destroy() {
    _dwDestroy?.call();
    _progressCallable?.close();
    _progressCallable = null;
    _progressCallback = null;
    _inited = false;
    _activeConfig = null;
    _clientId = '';
  }

  /// 流量闸门：由 App 层根据网络状态主动下发。
  ///
  /// networkType: 0=无网络, 1=WiFi, 2=移动数据
  /// 无网络时暂停所有下载与做种流量；有网络时恢复并唤醒调度。
  static int setNetworkType(int networkType) {
    _networkType = networkType;
    final current = _activeConfig;
    if (current == null || !_inited) return -1;
    // NetworkManager 只在用户允许移动网络下载时传入 2。
    final config = {...current, 'network_type': networkType, 'allow_mobile_data': networkType == 2};
    final DwResult<Map<String, dynamic>> result = _callAction(_dwSetConfig, config);
    if (result.code == DwReason.none.value) _activeConfig = config;
    return result.code;
  }

  // ========== 任务接口 ==========

  /// 包装操作类响应为兼容记录（count 恒 0，仅为保持既有调用方签名）
  static OperationResult _toResult(DwResult<Map<String, dynamic>> resp, TaskKey? key) =>
      (count: 0, code: DwReason.fromValue(resp.code), message: resp.message, key: key);

  /// 添加 HTTP 任务。文件名和保存目录由 wrapper 决定。
  static DwResult<Map<String, dynamic>> addTask({required String url}) =>
      _callAction(_dwAddTask, {'protocol': kKeyTypeHttp, 'client_id': _clientId, 'url': url});

  /// 添加 BT 任务。Wrapper 从磁力链接或种子文件计算任务标识。
  static DwResult<Map<String, dynamic>> addTorrentTask({
    String? magnetLink,
    String? torrentFile,
    List<int>? fileIndexes,
    int? filePriority,
  }) {
    final bool hasMagnet = magnetLink != null && magnetLink.isNotEmpty;
    final bool hasTorrent = torrentFile != null && torrentFile.isNotEmpty;
    if (!hasMagnet && !hasTorrent) {
      return DwResult<Map<String, dynamic>>(code: DwReason.invalidInput.value, message: '请提供磁力链接或种子文件');
    }

    return _callAction(_dwAddTask, {
      'protocol': kKeyTypeBt,
      'client_id': _clientId,
      if (hasMagnet) 'magnet_link': magnetLink,
      if (hasTorrent) 'torrent_file': torrentFile,
      if (fileIndexes != null && fileIndexes.isNotEmpty) 'file_indexes': fileIndexes,
      'file_priority': ?filePriority,
    });
  }

  /// 暂停任务
  ///
  /// [key] 任务唯一键；协议由 `key.keyType` 决定（与 dw_protocol_t 同值）。
  static OperationResult pauseTask(TaskKey key) => _toResult(_callAction(_dwPauseTask, _identity(key)), key);

  /// 恢复任务（HTTP / BT 共用）
  ///
  /// 续传语义已下沉到库内：仅需 [key]，库内按 key 回读全字段还原引擎参数
  /// 与 resume_data，无需再由上层重建参数结构。
  static OperationResult resumeTask(TaskKey key) => _toResult(_callAction(_dwResumeTask, _identity(key)), key);

  static OperationResult setFilePriority(TaskKey key, List<int> fileIndexes) =>
      _toResult(_callAction(_dwSetFilePriority, {..._identity(key), 'file_indexes': fileIndexes}), key);

  static bool get supportsFilePriority => _dwSetFilePriority != null;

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
  /// 对应 list_tasks，任务数组位于响应的 data 字段。
  static List<TaskSnapshot> listTasks() {
    if (_dwListTasks == null) return const [];
    final resp = _callJson(_dwListTasks!, jsonEncode({'client_id': _clientId}));
    if (resp?['code'] != 0) return const [];
    final tasks = resp?['data'] as List? ?? const [];
    return tasks.map((t) => TaskSnapshot.fromJson(t as Map<String, dynamic>)).toList();
  }

  /// 旧版 Wrapper 缺少这些符号时仍可直接播放已下载文件。
  static Uri? startPlaybackProxy(String taskId, int fileIndex) {
    final DynamicLibrary? lib = _lib;
    if (lib == null ||
        !lib.providesSymbol('dw_proxy_start') ||
        !lib.providesSymbol('dw_proxy_get_url') ||
        !lib.providesSymbol('dw_proxy_stop')) {
      return null;
    }
    final start = lib.lookupFunction<Int32 Function(), int Function()>('dw_proxy_start');
    final url = lib
        .lookupFunction<
          Pointer<Utf8> Function(Pointer<Utf8>, Int32, Pointer<Utf8>, Int32),
          Pointer<Utf8> Function(Pointer<Utf8>, int, Pointer<Utf8>, int)
        >('dw_proxy_get_url');
    if (start() <= 0) return null;
    final client = _clientId.toNativeUtf8();
    final task = taskId.toNativeUtf8();
    try {
      final String value = url(client, kKeyTypeBt, task, fileIndex).toDartString();
      return value.isEmpty ? null : Uri.tryParse(value);
    } finally {
      calloc.free(client);
      calloc.free(task);
    }
  }

  static Uri? startFilePlaybackProxy(String fullPath) {
    final lib = _lib;
    if (lib == null ||
        !lib.providesSymbol('dw_proxy_start') ||
        !lib.providesSymbol('dw_proxy_get_path_url') ||
        !lib.providesSymbol('dw_proxy_stop')) {
      return null;
    }

    final start = lib.lookupFunction<Int32 Function(), int Function()>('dw_proxy_start');
    final url = lib.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>), Pointer<Utf8> Function(Pointer<Utf8>)>(
      'dw_proxy_get_path_url',
    );
    if (start() <= 0) return null;
    final path = fullPath.toNativeUtf8();
    try {
      final value = url(path).toDartString();
      final uri = value.isEmpty ? null : Uri.tryParse(value);
      if (uri == null) stopPlaybackProxy();
      return uri;
    } finally {
      calloc.free(path);
    }
  }

  static void stopPlaybackProxy() {
    final DynamicLibrary? lib = _lib;
    if (lib == null || !lib.providesSymbol('dw_proxy_stop')) return;
    lib.lookupFunction<Void Function(), void Function()>('dw_proxy_stop')();
  }

  /// 按任务 ID 读取完整快照，文件列表仅在详情查询中解析。
  static DwResult<Map<String, dynamic>> getTask(String taskId) =>
      _callResult(_dwGetTask, jsonEncode({'task_id': taskId}), (raw) => raw as Map<String, dynamic>);

  // ========== BT 工具 ==========

  /// 磁力链接解析，成功时 data 为 info_hash。
  static DwResult<String> parseMagnet(String magnet) => _callResult(_dwParseMagnet, magnet, (raw) {
    final data = raw as Map<String, dynamic>;
    return _readInfoHash(data);
  });

  /// 种子解析，成功时 data 为文件清单。
  static DwResult<List<TaskFile>> parseTorrentFile(String path) => _callResult(_dwParseTorrentFile, path, (raw) {
    final data = raw as Map<String, dynamic>;
    return (data['files'] as List? ?? const [])
        .map((file) => TaskFile.fromJson(file as Map<String, dynamic>))
        .toList(growable: false);
  });

  static String _readInfoHash(Map<String, dynamic> data) {
    final infoHash = data['info_hash'] as String;
    if (infoHash.isEmpty) throw const FormatException('info_hash 为空');
    return infoHash;
  }

  // ========== 本地文件浏览与管理 ==========

  /// 读取物理目录中的直接子项，命中的文件包含关联任务 ID。
  static DwResult<List<TaskFile>> getFiles(String dirPath) =>
      _callResult(_dwGetFiles, jsonEncode({'dir_path': dirPath}), (raw) {
        return (raw as List).map((file) => TaskFile.fromJson(file as Map<String, dynamic>)).toList(growable: false);
      });

  static bool savePlaybackProgress(String fullPath, int positionMs, int durationMs) {
    final save = _dwSavePlaybackProgress;
    if (save == null) return false;
    return _callAction(save, {'full_path': fullPath, 'position_ms': positionMs, 'duration_ms': durationMs}).code ==
        DwReason.none.value;
  }

  /// 扫描本地文件：校验既有记录存在性 + 增量发现新文件/目录。
  ///
  /// 1. 校验既有本地文件条目：物理文件不存在则删除记录，经进度回调通知 App。
  /// 2. 扫描 [catalogPaths] 目录集合，将未登记的条目注册为本地文件条目。
  /// 返回本次新增的记录数量。
  static int scanLocalFile(List<String> catalogPaths) {
    if (_dwScanLocalFile == null || catalogPaths.isEmpty) return 0;
    final resp = _callJson(_dwScanLocalFile!, jsonEncode({'client_id': _clientId, 'catalog_paths': catalogPaths}));
    if (resp?['code'] != 0) return 0;
    return ((resp!['data'] as Map<String, dynamic>?)?['affected_count'] as num?)?.toInt() ?? 0;
  }
}
