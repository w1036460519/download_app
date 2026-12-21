import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb, ValueListenable, ValueNotifier;

import '../log_manager.dart';
import '../task_status.dart';
import 'discovery_nodes.dart';
import 'engine_http.dart';
import 'engine_web.dart' if (dart.library.io) 'engine_native.dart';
import 'kernel_files.dart';
import 'kernel_tasks.dart';
import 'models/dw_result.dart';
import 'models/task_file.dart';
import 'models/task_snapshot.dart';

export 'discovery_nodes.dart';
export 'kernel_tasks.dart' show TaskDetails, TorrentPreview;
export 'models/dw_result.dart';
export 'models/task_file.dart';
export 'models/task_snapshot.dart';

typedef OperationResult = ({DwReason code, String message});

/// 宿主只用 FFI 启停内核，任务和配置共用一个带认证的 v1 客户端。
class DownloadEngineBinding {
  static final _host = EngineHost();
  static String? get runtime => _host.runtime;
  static EngineHttp? _http;
  static KernelTasks? _tasks;
  static final _inbound = ValueNotifier<InboundStatus?>(null);
  static ValueListenable<InboundStatus?> get inbound => _inbound;
  static TaskPoller<TaskSnapshot>? _poller;
  static String? _startup;
  static int _networkType = 1;
  static bool _ready = false;
  static bool _allowMobileData = false;
  static int _generation = 0;
  static Future<void> _pending = Future.value();

  static void initialize() => _host.initialize();

  // 保证读取任务、写入本机恢复记录和删除相互有序。失败不能阻塞后续请求。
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
          final client = await _host.start({...options, 'max_concurrent_downloads': maxConcurrentDownloads});
          if (generation != _generation) {
            client.close();
            _host.stop();
            return 1;
          }
          _http = client;
          _startup = jsonEncode(options);
          // 恢复来源和分享策略期间不允许网络传输。
          if (!kIsWeb) await client.read<void>('v1/online', {'online': false}, (_) {});
          final tasks = KernelTasks(client, clientId, kIsWeb ? null : KernelFiles(documentPath, clientId));
          await tasks.initialize();
          if (generation != _generation) return 1;
          _tasks = tasks;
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
            final code = await setNetworkPolicy(networkType: _networkType, allowMobileData: _allowMobileData);
            if (code != 0 && generation == _generation) {
              _close();
              return code;
            }
          }
        }
        return generation == _generation ? 0 : 1;
      });
    } catch (error) {
      LogManager.instance.e('[引擎] 启动或配置失败 type=${error.runtimeType}');
      if (generation == _generation && !_ready) _close();
      return 1;
    }
  }

  static Future<void> _network(EngineHttp http, bool changed) async {
    final online = _networkType == 1 || (_networkType == 2 && _allowMobileData);
    if (changed && online) await http.read<void>('v1/network-changed', {}, (_) {});
    await http.read<void>('v1/online', {'online': online}, (_) {});
    // UDP 端口随网络重建。状态查询失败不能改变已生效的网络策略。
    InboundStatus? status;
    try {
      status = await http.read('v1/session', null, readInboundStatus);
    } catch (error) {
      LogManager.instance.w('[引擎] 无法读取入站状态 type=${error.runtimeType}');
    }
    if (http == _http) _inbound.value = status;
  }

  // 网络监听先于首次配置启动。离线信号不能等待任务命令排空。
  static Future<void> _networkPending = Future.value();
  static Future<int> setNetworkPolicy({required int networkType, required bool allowMobileData}) async {
    final changed = networkType != _networkType;
    _networkType = networkType;
    _allowMobileData = allowMobileData;
    final http = _http;
    if (kIsWeb || http == null || !_ready) return 0;
    final pending = _networkPending.then((_) async {
      if (http == _http) await _network(http, changed);
    });
    _networkPending = pending.catchError((Object _) {});
    try {
      await pending;
      return 0;
    } catch (_) {
      return 1;
    }
  }

  static Future<void> startPolling(
    void Function(TaskSnapshot) onChange,
    void Function(List<TaskSnapshot>) onReload,
  ) async {
    _poller?.stop();
    final poller = TaskPoller<TaskSnapshot>(
      listTasks,
      (t) => t.key,
      (t) => TaskSnapshot.deleted(t.key),
      onChange,
      onReload,
      LogManager.instance.w,
      changed: (item, old) => item.needsRefresh(old),
    );
    _poller = poller;
    await poller.start();
  }

  static void _close() {
    _poller?.stop();
    _poller = null;
    _http?.close();
    _http = null;
    _ready = false;
    _tasks = null;
    _inbound.value = null;
    _startup = null;
    _host.stop();
  }

  static void destroy() {
    _generation++;
    _close();
    _networkType = 1;
    _allowMobileData = false;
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
    } catch (error) {
      LogManager.instance.w('[下载服务] 请求失败 type=${error.runtimeType}');
      return DwResult(code: 1, message: _tasks == null ? '下载服务尚未连接' : '操作未完成，请检查目录及服务状态');
    }
  }

  static Future<DwResult<void>> addTask({required String url, required String savePath}) =>
      _run((t) => t.addLink(url.trim(), savePath));

  static Future<DwResult<void>> addTorrentTask({
    String? magnetLink,
    String? torrentFile,
    String? infoHash,
    List<int>? fileIndexes,
    required String savePath,
  }) => _run((t) async {
    if (magnetLink != null && torrentFile == null && fileIndexes == null) return t.addLink(magnetLink, savePath);
    if (torrentFile == null || magnetLink != null) return const DwResult(code: 3, message: '无效的种子来源');
    return t.addTorrent(torrentFile, infoHash, savePath, fileIndexes);
  });

  static Future<DwResult<TorrentPreview>> parseTorrentFile(String path) =>
      _run((t) async => DwResult(code: 0, data: await t.preview(path)));

  static Future<DwResult<List<TaskFile>>> getFiles(String path) => _run(
    (t) async =>
        kIsWeb ? const DwResult(code: 3, message: '网页无法读取本机目录') : DwResult(code: 0, data: await t.directory(path)),
  );

  static Future<DwResult<TaskDetails>> getTask(TaskKey key) => _run((t) => t.detail(key));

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
      'v1/limits',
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
    final current = await t.http.read('v1/limits', {'scope': scope}, (data) => data as JsonObject);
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
