import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:download_app/task_status.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path/path.dart' as p;

import '../diagnostics/windows_runtime.dart';
import '../playback_history.dart';
import 'models/dw_result.dart';
import 'models/task_file.dart';
import 'models/task_snapshot.dart';

export 'models/dw_result.dart';
export 'models/task_file.dart';
export 'models/task_snapshot.dart';

typedef OperationResult = ({DwReason code, String message});
typedef TaskDetails = ({TaskSnapshot snapshot, List<TaskFile> files, String torrentPath});
typedef _ProgressNative = Void Function(Uint64, Pointer<Utf8>);
typedef _TaskCall = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _Json = Map<String, dynamic>;

typedef _EngineConfig = ({
  String appId,
  String documentPath,
  int maxConcurrentDownloads,
  int maxRetries,
  int downloadRateLimit,
  int seedRatioLimit,
});

/// 通过 UTF-8 JSON 和 Rust 交换数据。
class DownloadWrapperBinding {
  static DynamicLibrary? _library;
  static String? _runtime;
  static String? get runtime => _runtime;
  static _EngineConfig? _config;
  static int _networkType = 1;
  static bool _allowMobileData = false;
  static NativeCallable<_ProgressNative>? _progress;

  static late _TaskCall _init;
  static late _TaskCall _configure;
  static late void Function() _destroy;
  static late _TaskCall _add;
  static late _TaskCall _pause;
  static late _TaskCall _resume;
  static late _TaskCall _delete;
  static late _TaskCall _get;
  static late _TaskCall _parse;
  static late _TaskCall _listTasks;
  static late _TaskCall _getFiles;
  static late void Function(Pointer<Utf8>) _release;
  static late Pointer<Utf8> Function(int, Pointer<Utf8>) _claimTaskEvent;
  static late void Function(Pointer<NativeFunction<_ProgressNative>>) _setProgress;

  static void initialize() {
    if (_library != null) return;
    final library = _loadLibrary();
    const expectedAbi = 8;
    final actualAbi = library.providesSymbol('download_abi_version')
        ? library.lookupFunction<Uint32 Function(), int Function()>('download_abi_version')()
        : null;
    if (Platform.isWindows) _runtime = windowsRuntime(library, actualAbi);
    if (actualAbi != expectedAbi) {
      final source =
          Platform.environment['DW_LIB_PATH'] ??
          (Platform.isIOS ? 'iOS App 内静态库' : '${Platform.operatingSystem} ${Abi.current()}');
      final detected = actualAbi?.toString() ?? '缺少 download_abi_version 符号';
      throw StateError('下载库接口版本不匹配（$source，期望 ABI $expectedAbi，实际 $detected），请同步当前 Rust 构建产物并重新构建 App');
    }
    _TaskCall task(String symbol) => library.lookupFunction<_TaskCall, _TaskCall>(symbol);

    _init = task('init');
    _configure = task('set_config');
    _destroy = library.lookupFunction<Void Function(), void Function()>('destroy');
    _add = task('add_task');
    _pause = task('pause_task');
    _resume = task('resume_task');
    _delete = task('delete_task');
    _get = task('get_task');
    _parse = task('parse_task');
    _listTasks = task('list_tasks');
    _getFiles = task('get_files');
    _release = library.lookupFunction<Void Function(Pointer<Utf8>), void Function(Pointer<Utf8>)>(
      'release_task_result',
    );
    _claimTaskEvent = library
        .lookupFunction<Pointer<Utf8> Function(Uint64, Pointer<Utf8>), Pointer<Utf8> Function(int, Pointer<Utf8>)>(
          'claim_task_event',
        );
    _setProgress = library
        .lookupFunction<
          Void Function(Pointer<NativeFunction<_ProgressNative>>),
          void Function(Pointer<NativeFunction<_ProgressNative>>)
        >('set_progress_callback');
    _library = library;
  }

  static DynamicLibrary _loadLibrary() {
    final override = Platform.environment['DW_LIB_PATH'];
    if (override != null && override.isNotEmpty) return DynamicLibrary.open(override);
    if (Platform.isIOS) return DynamicLibrary.process();
    final name = switch (Abi.current()) {
      Abi.macosArm64 || Abi.macosX64 => 'download-macos-universal.dylib',
      Abi.linuxX64 => 'download-linux-x64.so',
      Abi.linuxArm64 => 'download-linux-arm64.so',
      Abi.windowsX64 => 'download-windows-x64.dll',
      Abi.windowsArm64 => 'download-windows-arm64.dll',
      Abi.androidArm64 => 'download-android-arm64.so',
      Abi.androidX64 => 'download-android-x64.so',
      _ => throw UnsupportedError('Unsupported ABI: ${Abi.current()}'),
    };
    debugPrint('[DownloadWrapper] libName=$name');
    try {
      // 桌面发布包以可执行文件为基准，启动目录和 Flutter 引擎的 RUNPATH 均不可靠。
      final directory = p.dirname(Platform.resolvedExecutable);
      if (Platform.isLinux) return DynamicLibrary.open(p.join(directory, 'lib', name));
      if (Platform.isWindows) return DynamicLibrary.open(p.join(directory, name));
      return DynamicLibrary.open(name);
    } on ArgumentError {
      if (Platform.isMacOS) return DynamicLibrary.process();
      rethrow;
    }
  }

  static Future<int> setConfig({
    required String clientId,
    required String documentPath,
    int maxRetries = 10,
    int maxConcurrentDownloads = 5,
    int downloadRateLimit = 0,
    int seedRatioLimit = 0,
  }) async {
    final config = (
      appId: clientId,
      documentPath: documentPath,
      maxConcurrentDownloads: maxConcurrentDownloads,
      maxRetries: maxRetries,
      downloadRateLimit: downloadRateLimit,
      seedRatioLimit: seedRatioLimit,
    );
    // 初次启动让出事件循环，再读取最新网络策略。热更新保持原有调用顺序。
    if (_config == null) await Future<void>.delayed(Duration.zero);
    final code = _sendConfig(_config == null ? _init : _configure, _configRequest(config));
    if (code != 0) return code;
    _config = config;
    return 0;
  }

  static _Json _configRequest(_EngineConfig config) => {
    'client_id': config.appId,
    'document_path': config.documentPath,
    'max_concurrent_downloads': config.maxConcurrentDownloads,
    'max_retries': config.maxRetries,
    'dl_rate_limit': config.downloadRateLimit,
    'seed_ratio_limit': config.seedRatioLimit,
    'network_type': _networkType,
    'allow_mobile_data': _allowMobileData,
  };

  static int _sendConfig(_TaskCall call, _Json request) {
    final result = _invoke<void>(call, request, (_) {});
    if (!result.isSuccess) debugPrint('[DownloadWrapper] ${result.message}');
    return result.code;
  }

  static int setNetworkPolicy({required int networkType, required bool allowMobileData}) {
    final previousType = _networkType;
    final previousPermission = _allowMobileData;
    _networkType = networkType;
    _allowMobileData = allowMobileData;

    // 首次初始化会把已探测到的网络策略随配置一起下发。
    final current = _config;
    if (current == null) return 0;

    final code = _sendConfig(_configure, _configRequest(current));
    if (code != 0) {
      _networkType = previousType;
      _allowMobileData = previousPermission;
    }
    return code;
  }

  /// 接收 Rust 直接推送的 JSON 批次，只处理仍归当前订阅的批次。
  static void setProgressCallback(void Function(TaskSnapshot task)? callback) {
    if (_library == null) return;
    _setProgress(nullptr);
    _progress?.close();
    _progress = null;
    if (callback == null) return;
    final listener = NativeCallable<_ProgressNative>.listener((int batchId, Pointer<Utf8> pointer) {
      final owned = _claimTaskEvent(batchId, pointer);
      if (owned == nullptr) return;
      final events = _readResult(owned, _tasks);
      for (final task in events.data ?? const <TaskSnapshot>[]) {
        callback(task);
      }
    });
    _progress = listener;
    _setProgress(listener.nativeFunction);
  }

  static void destroy() {
    if (_library == null) return;
    setProgressCallback(null);
    _destroy();
    _config = null;
    _networkType = 1;
    _allowMobileData = false;
  }

  static DwResult<void> addTask({required String url, required String savePath}) =>
      _task<void>(_add, (_) {}, protocol: kKeyTypeHttp, taskId: url, savePath: savePath);

  static DwResult<void> addTorrentTask({
    String? magnetLink,
    String? torrentFile,
    String? infoHash,
    List<int>? fileIndexes,
    required String savePath,
  }) => _task<void>(
    _add,
    (_) {},
    protocol: kKeyTypeBt,
    taskId: infoHash,
    magnetUrl: magnetLink,
    torrentPath: torrentFile,
    savePath: savePath,
    fileIndexes: fileIndexes,
  );

  static OperationResult pauseTask(TaskKey key) => _control(_pause, key);
  static OperationResult resumeTask(TaskKey key) => _control(_resume, key);
  static OperationResult deleteTask(TaskKey key, {bool deleteFiles = false}) =>
      _control(_delete, key, deleteFiles: deleteFiles);

  static OperationResult _control(_TaskCall call, TaskKey key, {bool deleteFiles = false}) {
    final result = _task<void>(
      call,
      (_) {},
      protocol: key.keyType,
      appId: key.clientId,
      taskId: key.naturalKey,
      deleteFiles: deleteFiles,
    );
    return (code: DwReason.fromValue(result.code), message: result.message);
  }

  static List<TaskSnapshot> listTasks() {
    final appId = _config?.appId;
    if (appId == null) return const [];
    return _invoke(_listTasks, {'app_id': appId}, _tasks).data ?? const [];
  }

  /// 下一轮事件循环读取启动快照，保留原生错误供启动页重试。
  static Future<List<TaskSnapshot>> loadInitialTasks() async {
    await Future<void>.delayed(Duration.zero);
    final appId = _config?.appId;
    if (appId == null) throw StateError('下载引擎尚未初始化');
    final result = _invoke(_listTasks, {'app_id': appId}, _tasks);
    if (!result.isSuccess) throw StateError('读取任务失败：${result.message}');
    return result.data!;
  }

  static DwResult<TaskDetails> getTask(TaskKey key) => _task(
    _get,
    (result) {
      final task = result as _Json;
      return (
        snapshot: _snapshot(task),
        files: _files(task['files']),
        torrentPath: task['torrent_path'] as String? ?? '',
      );
    },
    protocol: key.keyType,
    appId: key.clientId,
    taskId: key.naturalKey,
  );

  static Future<DwResult<({String infoHash, String? torrentPath})>> parseMagnet(String magnet) async {
    final result = await _parseAsync({'magnet_url': magnet});
    final parsed = result.data;
    return DwResult(
      code: result.code,
      message: result.message,
      data: parsed == null
          ? null
          : (infoHash: parsed['task_id'] as String, torrentPath: parsed['torrent_path'] as String?),
    );
  }

  static Future<DwResult<({String infoHash, String name, List<TaskFile> files})>> parseTorrentFile(String path) async {
    final result = await _parseAsync({'torrent_path': path});
    final parsed = result.data;
    return DwResult(
      code: result.code,
      message: result.message,
      data: parsed == null
          ? null
          : (
              infoHash: parsed['task_id'] as String,
              name: parsed['name'] as String? ?? '',
              files: _files(parsed['files']),
            ),
    );
  }

  static Future<DwResult<_Json>> _parseAsync(_Json params) {
    final request = {'app_id': _config?.appId, 'protocol': 'torrent', ...params};
    return Isolate.run(() {
      initialize();
      return _invoke(_parse, request, (data) => data as _Json);
    });
  }

  static DwResult<List<TaskFile>> getFiles(String path) => _invoke(_getFiles, {'directory': path}, _files);

  // 文件优先级尚未接入 Rust 引擎。
  static const bool supportsFilePriority = false;
  static OperationResult setFilePriority(TaskKey key, List<int> fileIndexes) =>
      (code: DwReason.fromValue(5), message: '文件优先级暂不可用');

  static DwResult<T> _task<T>(
    _TaskCall call,
    T Function(Object?) read, {
    required int protocol,
    String? appId,
    String? taskId,
    String? magnetUrl,
    String? torrentPath,
    List<int>? fileIndexes,
    String? savePath,
    bool deleteFiles = false,
  }) {
    if (fileIndexes?.any((index) => index < 0 || index > 0xffffffff) ?? false) {
      return DwResult<T>(code: DwReason.invalidInput.value, message: '文件索引无效');
    }
    return _invoke(call, {
      'app_id': appId ?? _config?.appId,
      'protocol': switch (protocol) {
        kKeyTypeHttp => 'http',
        kKeyTypeBt => 'torrent',
        _ => throw ArgumentError.value(protocol, 'protocol', '未知下载协议'),
      },
      'task_id': taskId,
      'magnet_url': magnetUrl,
      'torrent_path': torrentPath,
      'save_path': ?savePath,
      'file_selection': fileIndexes,
      'delete_files': deleteFiles,
    }, read);
  }

  static DwResult<T> _invoke<T>(_TaskCall call, _Json request, T Function(Object?) read) =>
      using((arena) => _readResult(call(jsonEncode(request).toNativeUtf8(allocator: arena)), read));

  static DwResult<T> _readResult<T>(Pointer<Utf8> pointer, T Function(Object?) read) {
    try {
      final result = jsonDecode(pointer.toDartString()) as _Json;
      final code = result['code'] as int;
      return DwResult(code: code, message: result['msg'] as String, data: code == 0 ? read(result['data']) : null);
    } finally {
      _release(pointer);
    }
  }

  static Iterable<_Json> _rows(Object? data) => (data as List<dynamic>? ?? const []).cast<_Json>();

  static List<double> _history(Object? values) => (values as List<dynamic>? ?? const [])
      .map((value) => (value as num?)?.toDouble() ?? -1.0)
      .toList(growable: false);

  static List<TaskSnapshot> _tasks(Object? data) => _rows(data).map(_snapshot).toList(growable: false);

  static TaskSnapshot _snapshot(_Json task) {
    final name = task['name'] as String;
    final keyType = switch (task['protocol']) {
      'http' => kKeyTypeHttp,
      'torrent' => kKeyTypeBt,
      _ => throw FormatException('未知下载协议', task['protocol']),
    };
    return TaskSnapshot(
      key: TaskKey(clientId: task['app_id'] as String, keyType: keyType, naturalKey: task['task_id'] as String),
      savePath: task['save_path'] as String,
      name: name,
      magnetLink: task['magnet_url'] as String? ?? '',
      isDirectory: task['is_directory'] as bool,
      extension: p.extension(name).replaceFirst('.', ''),
      status: TaskStatus.fromValue(task['status'] as int),
      totalSize: task['total_size'] as int? ?? -1,
      totalDone: task['downloaded'] as int,
      downloadRate: (task['download_rate'] as num?)?.toInt() ?? -1,
      uploadRate: (task['upload_rate'] as num?)?.toInt() ?? -1,
      httpParts: HttpPart.read(task['http_parts']),
      maxDownloadRate: (task['max_download_rate'] as num?)?.toInt() ?? -1,
      maxUploadRate: (task['max_upload_rate'] as num?)?.toInt() ?? -1,
      lastError: task['last_error'] as String? ?? '',
      createdAtMs: task['created_at'] as int,
      modifiedAtMs: task['modified_at'] as int,
      completedAtMs: task['completed_at'] as int,
      isDelete: task['deleted'] as bool,
      downloadRateHistory: _history(task['download_rate_history']),
      uploadRateHistory: _history(task['upload_rate_history']),
    );
  }

  static List<TaskFile> _files(Object? data) => _rows(data)
      .map((file) {
        final selected = file['selected'] as bool?;
        final path = file['full_path'] as String? ?? '';
        final size = file['size'] as int? ?? -1;
        final playback = PlaybackHistory.instance.lookup(path, size);
        return TaskFile(
          fileIndex: file['index'] as int? ?? -1,
          name: file['name'] as String,
          path: file['path'] as String,
          fullPath: path,
          playbackPositionMs: playback?.positionMs ?? 0,
          playbackDurationMs: playback?.durationMs ?? 0,
          taskId: file['task_id'] as String?,
          isDirectory: file['is_directory'] as bool,
          totalSize: size,
          totalDone: file['downloaded'] as int?,
          prioritize: selected == null ? null : (selected ? 4 : 0),
          segments: _rows(file['segments'])
              .map((segment) {
                return FileSegment(
                  start: segment['start'] as int,
                  end: (segment['end'] as int) - 1,
                  status: switch (segment['status']) {
                    'pending' => FileSegmentStatus.notDownloaded,
                    'downloaded' => FileSegmentStatus.downloaded,
                    _ => throw FormatException('未知的文件区间状态', segment['status']),
                  },
                );
              })
              .toList(growable: false),
        );
      })
      .toList(growable: false);
}
