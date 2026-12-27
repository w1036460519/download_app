import 'dart:convert';
import 'dart:io' show FileSystemException;

import 'package:flutter/foundation.dart' show kIsWeb, ValueListenable, ValueNotifier;

import '../log_manager.dart';
import '../task_status.dart';
import 'bt_tasks.dart';
import 'discovery_nodes.dart';
import 'engine_http.dart';
import 'engine_web.dart' if (dart.library.io) 'engine_native.dart';
import 'file_ownership.dart';
import 'kernel_files.dart' show taskRef;
import 'kernel_tasks.dart';
import 'models/bt_traffic.dart';
import 'models/dw_result.dart';
import 'models/task_file.dart';
import 'models/task_snapshot.dart';
import 'network_policy.dart';
import 'storage_diagnostics.dart';
import 'task_subscription.dart';

export 'bt_tasks.dart' show BtSelection, BtPeer, BtTracker, TrackerUpdate;
export 'discovery_nodes.dart';
export 'kernel_tasks.dart' show TaskDetails, TorrentPreview;
export 'models/dw_result.dart';
export 'models/task_file.dart';
export 'models/task_snapshot.dart';
export 'network_policy.dart' show NetworkPolicyState;

typedef OperationResult = ({DwReason code, String message});
typedef AppConfigValue = ({bool found, Object? value});

/// 宿主只用 FFI 启停内核，任务和配置共用 HTTP 客户端。
class DownloadEngineBinding {
  static const defaultDownloads = 20;

  static final _host = EngineHost();
  static String? get runtime => _host.runtime;
  static EngineHttp? _http;
  static EngineHttp get gateway => _session.http;
  static Uri? media(TaskKey? key, int index) {
    final http = _http;
    final id = key?.kernelId;
    if (id == null || key == null || http == null) return null;
    return http.target(key.clientId).media(id, index);
  }

  static KernelTasks? _tasks;
  static final _traffic = ValueNotifier<BtTraffic?>(null);
  static ValueListenable<BtTraffic?> get btTraffic => _traffic;
  static final _network = NetworkPolicySync();
  static ValueListenable<InboundStatus?> get inbound => _network.inbound;
  static ValueListenable<NetworkPolicyState> get networkState => _network.state;
  static TaskSubscription? _events;
  static String? _startup;
  static bool _ready = false;
  static int _generation = 0;
  static Future<void> _pending = Future.value();

  static void initialize() => _host.initialize();

  // 串行提交请求，避免过期列表覆盖新状态。失败不能阻塞后续请求。
  static Future<T> _serial<T>(Future<T> Function() run) {
    final generation = _generation;
    final result = _pending.then((_) {
      if (generation != _generation) throw StateError('服务已停止');
      return run();
    });
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  static Future<int> setConfig({
    required String clientId,
    required String documentPath,
    int maxRetries = 10,
    int maxConcurrentDownloads = 5,
    List<String> trackers = const [],
    Map<String, Object?>? proxy,
    int seedRatioLimit = 0,
    bool seedingEnabled = true,
    bool loopbackOnly = false,
    DiscoveryNodes? nodes,
    int btPort = DiscoveryNodes.btPort,
    int ed2kPort = DiscoveryNodes.ed2kPort,
  }) async {
    if (proxy != null || seedRatioLimit < 0 || maxConcurrentDownloads < 1 || maxConcurrentDownloads > 256) return 3;
    final DiscoveryNodes sources;
    try {
      sources = nodes ?? (loopbackOnly ? DiscoveryNodes.parse({}) : DiscoveryNodes.defaults());
    } on FormatException {
      return 3;
    }
    final options = <String, dynamic>{
      ...sources.toJson(),
      'client_id': clientId,
      'document_path': documentPath,
      'max_retries': maxRetries,
      'loopback_only': loopbackOnly,
      'bt_port': btPort,
      'ed2k_port': ed2kPort,
    };
    final generation = _generation;
    try {
      return await _serial(() async {
        final starting = _http == null;
        if (starting) {
          final client = await _host.start({
            ...options,
            if (!kIsWeb) 'start_offline': true,
            // HTTP 作业容量只在启动时读取。实际并发数在联网前通过 SetSlots 设置，运行时可调高。
            'max_concurrent_downloads': maxConcurrentDownloads < defaultDownloads
                ? defaultDownloads
                : maxConcurrentDownloads,
          });
          if (generation != _generation) {
            client.close();
            _host.stop();
            return 1;
          }
          _http = client;
          _startup = jsonEncode(options);
          // 完成网络和分享策略配置后才允许传输。
          if (!kIsWeb) await client.read<void>('online', {'online': false}, (_) {});
          if (generation != _generation) return 1;
          _tasks = KernelTasks(
            client,
            client.clientId,
            onTraffic: (value) {
              if (identical(_http, client)) _traffic.value = value;
            },
          );
        } else if (_startup != jsonEncode(options)) {
          return 3;
        }
        if (!kIsWeb) {
          await _tasks!.configure(
            shareRatio: seedRatioLimit,
            enabled: seedingEnabled,
            trackerUrls: trackers,
            slots: maxConcurrentDownloads,
          );
          if (starting) {
            if (generation != _generation) return 1;
            _ready = true;
            final code = await _network.attach(_http!);
            if (code != 0 && generation == _generation) {
              _close();
              return code;
            }
          }
        }
        return generation == _generation ? 0 : 1;
      });
    } catch (error) {
      LogManager.instance.e(
        error is FileSystemException ? hostFileError('initialize', error) : '[引擎] 启动或配置失败 type=${error.runtimeType}',
      );
      if (generation == _generation && !_ready) _close();
      return 1;
    }
  }

  static Future<int> setNetworkPolicy({
    required int networkType,
    required bool allowMobileData,
    bool? networkDisabled,
  }) => kIsWeb
      ? Future.value(0)
      : _network.set(networkType: networkType, allowMobileData: allowMobileData, networkDisabled: networkDisabled);

  /// 所有页面共用会话订阅。首帧前先建立通知通道，断线后按新游标补齐快照。
  static Future<void> subscribeTasks(
    void Function(TaskSnapshot) onChange,
    void Function(List<TaskSnapshot>) onReload,
  ) async {
    final session = _session;
    final events = _events ??= TaskSubscription(
      http: session.http,
      synchronize: (reconnect) => _serial(() => session.synchronize(reconnect: reconnect)),
      onChange: onChange,
      onReload: onReload,
    );
    // 启动故障必须回到可重试的启动页，不能永久停在启动动画。
    try {
      await events.start().timeout(const Duration(seconds: 30));
    } catch (_) {
      if (identical(_events, events)) _events = null;
      events.stop();
      rethrow;
    }
  }

  static void resumeTaskEvents() => _events?.resume();

  static void _close() {
    _events?.stop();
    _events = null;
    _http?.close();
    _http = null;
    _ready = false;
    _tasks = null;
    _traffic.value = null;
    _network.detach();
    _startup = null;
    _host.stop();
  }

  static void destroy() {
    _generation++;
    _close();
  }

  static KernelTasks get _session => _tasks ?? (throw StateError('下载服务尚未连接'));
  static Future<List<TaskSnapshot>> listTasks() => _serial(() => _session.list());

  static Future<List<TaskSnapshot>> loadInitialTasks() => listTasks();

  static Future<DwResult<T>> _run<T>(Future<DwResult<T>> Function(KernelTasks) run) async {
    try {
      return await _serial(() => run(_session));
    } on EngineRequestError catch (error) {
      return DwResult(code: error.code, message: error.message);
    } on FormatException catch (error) {
      return DwResult(code: 3, message: error.message);
    } on FileSystemException catch (error) {
      LogManager.instance.e(hostFileError('task_files', error));
      return const DwResult(code: 1, message: '操作未完成，请检查目录及服务状态');
    } catch (error) {
      LogManager.instance.w('[下载服务] 请求失败 type=${error.runtimeType}');
      return DwResult(code: 1, message: _tasks == null ? '下载服务尚未连接' : '操作未完成，请检查目录及服务状态');
    }
  }

  /// 应用配置跟随内核数据库保存。键不存在和显式写入 JSON null 由 found 区分。
  static Future<DwResult<AppConfigValue>> getAppConfig(String key) => _run(
    (t) => t.http.call('config/get', {'key': key}, (data) {
      if (data case {'found': bool found, 'value': final value}) return (found: found, value: value);
      throw const FormatException('应用配置格式无效');
    }),
  );

  /// 仅保存 JSON 值。并发数、限速等运行策略仍由对应的引擎命令更新。
  static Future<DwResult<void>> setAppConfig(String key, Object? value) =>
      _run((t) => t.http.call<void>('config/set', {'key': key, 'value': value}, (_) {}));

  static Future<DwResult<void>> deleteAppConfig(String key) =>
      _run((t) => t.http.call<void>('config/delete', {'key': key}, (_) {}));

  static Future<DwResult<void>> addTask({required String url, required String savePath}) =>
      _run((t) => t.addLink(url.trim(), savePath));

  static Future<DwResult<void>> addTorrentTask({
    required String torrentFile,
    TorrentPreview? preview,
    List<int>? fileIndexes,
    required String savePath,
  }) => _run((t) => t.addTorrent(torrentFile, preview, savePath, fileIndexes));

  static Future<DwResult<TorrentPreview>> parseTorrentFile(String path) =>
      _run((t) async => DwResult(code: 0, data: await t.preview(path)));

  static Future<DwResult<List<TaskFile>>> getFiles(String path) => _run(
    (t) async =>
        kIsWeb ? const DwResult(code: 3, message: '网页无法读取本机目录') : DwResult(code: 0, data: await t.directory(path)),
  );

  /// 核对和删除须共用串行队列，避免在两步之间又添加任务或分配同一路径。
  /// 回调只执行本地文件操作，不能再次调用引擎接口。
  static Future<void> withFileOwnership(List<String> paths, Future<void> Function(Set<String>) action) =>
      _serial(() async {
        final session = _session;
        final owned = await readOwnedPaths(session.http, paths);
        if (!identical(_tasks, session)) throw StateError('下载服务已停止');
        await action(owned);
      });

  static Future<DwResult<TaskDetails>> getTask(TaskKey key) {
    final current = _events?.currentDetail(key);
    return current == null ? _run((t) => t.detail(key)) : Future.value(current);
  }

  static Future<DwResult<BtSelection>> btSelection(TaskKey key) => _run((t) => t.selection(key));

  static Future<DwResult<void>> selectBtFiles(BtSelection layout, Set<int> selected) =>
      _run((t) => t.selectFiles(layout, selected));

  static Future<DwResult<List<BtPeer>>> btPeers(TaskKey key) => _run((t) => t.peers(key));

  static Future<DwResult<List<BtTracker>>> btTrackers(TaskKey key) => _run((t) => t.trackers(key));

  static Future<DwResult<TrackerUpdate>> updateBtTrackers(TaskKey key, List<String> urls, bool? announce) =>
      _run((t) => t.updateTrackers(key, urls, announce));

  static Future<DwResult<void>> setSharingStopped(TaskKey key, bool stopped) =>
      _run((t) => t.setSharingStopped(key, stopped));

  static Future<DwResult<void>> setPriority(TaskKey key, int priority) => _run((t) {
    final id = key.kernelId;
    if (id == null || key.clientId != t.clientId || priority < 0 || priority > 255) {
      return Future.value(const DwResult<void>(code: 3, message: '任务或优先级无效'));
    }
    return t.http.command({
      'Priority': [taskRef(id)['task_id'], priority],
    });
  });

  static Future<OperationResult> pauseTask(TaskKey key) => _control('Pause', key);
  static Future<OperationResult> resumeTask(TaskKey key) => _control('Resume', key);
  static Future<OperationResult> deleteTask(TaskKey key, {bool deleteFiles = false}) =>
      _control(deleteFiles ? 'Purge' : 'Remove', key);

  static Future<OperationResult> _control(String action, TaskKey key) async {
    final result = await _run((t) => t.control(action, key));
    return (code: DwReason.fromValue(result.code), message: result.message);
  }

  static Future<DwResult<int>> getLimit({required bool upload}) => _run(
    (t) => t.http.call(
      'limits',
      {
        'scope': {'Direction': upload ? 'Upload' : 'Download'},
      },
      (data) {
        final limit = (data as JsonObject)['current'];
        return switch (limit) {
          'Unlimited' => 0,
          'Blocked' => -1,
          {'Rate': {'bytes_per_second': final int rate}} => rate,
          _ => throw const FormatException('限速格式无效'),
        };
      },
    ),
  );

  /// 三种协议共用方向预算。提交读取到的版本，避免覆盖并发设置。
  static Future<DwResult<void>> setLimit({required bool upload, required int bytesPerSecond}) => _run((t) async {
    if (bytesPerSecond < 0) return const DwResult(code: 3, message: '限速不能为负数');
    final scope = {'Direction': upload ? 'Upload' : 'Download'};
    final current = await t.http.read('limits', {'scope': scope}, (data) => data as JsonObject);
    return t.http.command({
      'SetLimit': {
        'scope': scope,
        'expected': current['saved']?['revision'],
        'limit': bytesPerSecond == 0
            ? 'Unlimited'
            : {
                'Rate': {'bytes_per_second': bytesPerSecond, 'burst': 65536},
              },
      },
    });
  });
}
