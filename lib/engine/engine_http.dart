import 'package:web_socket_channel/web_socket_channel.dart';

import 'generated/engine.pb.dart' as pb;
import 'protocol_codec.dart';

import 'dart:async';

import 'package:http/http.dart' as http;

import 'models/dw_result.dart';
import 'storage_diagnostics.dart';
import 'transfer_diagnostics.dart';

typedef JsonObject = Map<String, dynamic>;

enum TaskSignal { ready, changed }

/// 在跨多个步骤的业务操作中保留原始业务码。消息只供调用方展示。
class EngineRequestError extends StateError {
  EngineRequestError(this.code, super.message);
  final int code;
}

/// 复用同一个 HTTP 客户端。超时后无法判断写操作是否生效，不能自动重发。
class EngineHttp {
  EngineHttp(
    this._base,
    this._client, {
    required this.clientId,
    this.resolvePort,
    Stream<List<int>> Function(Uri, Future<void>)? frames,
    this.onInfo,
    this.onWarning,
    this.onStorageError,
  }) : _frames = frames ?? _connect;
  final Stream<List<int>> Function(Uri, Future<void>) _frames;
  Uri _base;
  final String clientId;
  final int Function()? resolvePort;
  final _notifications = StreamController<pb.Event>.broadcast();
  Stream<pb.Event> get notifications => _notifications.stream;
  EngineHttp target(String id) => EngineHttp(_base, _client, clientId: id, resolvePort: resolvePort);
  Uri media((Object, int) id, int index) => _url('files/${id.$1}.${id.$2}.$index/content');

  Uri _url(String path) {
    final id = clientId;

    final port = resolvePort?.call();
    if (port != null && port > 0 && port != _base.port) _base = _base.replace(port: port);
    return _base.resolve('api/${Uri.encodeComponent(id)}/$path');
  }

  final http.Client _client;

  final void Function(String)? onInfo;
  final void Function(String)? onWarning;
  final void Function(String)? onStorageError;
  final _failures = <String, String>{};

  // 路径可能带查询参数。只记录已知操作名，错误原文和请求内容都不写入日志。
  static String _operation(String path) => switch (path.split('?').first) {
    'session' => '会话状态',
    'config/get' => '读取应用配置',
    'config/set' => '保存应用配置',
    'config/delete' => '删除应用配置',
    'tasks/list' => '任务列表',
    'tasks/changes' => '任务变更',
    'tasks/inspect' => '任务详情',
    'tasks/add' => '添加任务',
    'tasks/owned' => '核对文件归属',
    'bt/selection' => '读取文件选择',
    'bt/selection/update' => '修改文件选择',
    'bt/preview' => '预览种子',
    'bt/peers' => '读取 Peer',
    'bt/trackers' => '读取 Tracker',
    'bt/trackers/update' => '更新 Tracker',
    'commands' => '提交命令',
    'online' => '网络策略',
    'network-changed' => '网络变更',
    'limits' => '限速配置',
    'traffic' => '传输统计',
    _ => '未知操作',
  };

  void _warn(String path, String reason) {
    final operation = _operation(path);
    // 同一接口连续报相同错误时只记第一条。
    if (_failures[operation] == reason) return;
    _failures[operation] = reason;
    onWarning?.call('[引擎 HTTP] $operation失败，$reason');
  }

  void close() {
    _client.close();
    unawaited(_notifications.close());
  }

  Future<DwResult<T>> call<T>(String path, JsonObject? body, T Function(Object?) decode) async {
    // 管理请求只发送到当前引擎，拒绝跨地址跳转。
    final request = http.Request(body == null ? 'GET' : 'POST', _url(path))..followRedirects = false;
    if (body != null) {
      final params = Map<String, dynamic>.of(body);
      final torrent = params.remove('_torrent') as List<int>?;
      if ((torrent?.length ?? 0) > 16 * 1024 * 1024) return const DwResult(code: 3, message: '种子文件超过 16 MiB');
      request.headers['Content-Type'] = 'application/x-protobuf';
      request.bodyBytes = pb.Request(params: encodeRecord(params), torrent: torrent).writeToBuffer();
      if (request.bodyBytes.length - (torrent?.length ?? 0) > 4 * 1024 * 1024) {
        return const DwResult(code: 3, message: '管理请求超过 4 MiB，请减少文件数量或缩短保存路径');
      }
    }
    try {
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(Duration(seconds: path == 'session' ? 5 : 30));
      if (response.statusCode != 200) {
        _warn(path, 'HTTP ${response.statusCode}');
        if (response.statusCode == 413) return const DwResult(code: 3, message: '管理请求过大');
        final auth = response.statusCode == 401 || response.statusCode == 403;
        return DwResult(code: auth ? 4 : 2, message: '下载服务返回 HTTP ${response.statusCode}');
      }
      // HTTP 200 只表示服务端已经响应，业务是否成功还要看 code。
      final result = decodeReply(response.bodyBytes);
      if (resolvePort != null && _base.host == '127.0.0.1') {
        logTransferEvents(result, onInfo, onWarning);
        logStorageEvents(result['storage_events'], onWarning, onStorageError);
      }
      final code = result['code'] as int;
      // 只有显式的 data:null 才能用作任务已移除的确认。
      if (code == 0 && !result.containsKey('data')) throw const FormatException('响应缺少 data 字段');
      final reply = DwResult<T>(
        code: code,
        message: result['msg'] as String,
        data: code == 0 ? decode(result['data']) : null,
      );
      if (code != 0) {
        _warn(path, '业务码=$code');
      } else if (_failures.isNotEmpty) {
        _failures.remove(_operation(path));
      }
      return reply;
    } on TimeoutException {
      _warn(path, '请求超时');
      return DwResult(code: 2, message: '下载服务请求超时');
    } on http.ClientException catch (error) {
      _warn(path, '连接异常');
      return DwResult(code: 2, message: '下载服务连接失败，${error.message}');
    } on FormatException {
      _warn(path, '响应无法解析');
      return DwResult(code: 1, message: '下载服务返回了无效数据');
    } on TypeError {
      _warn(path, '响应字段类型不匹配');
      return DwResult(code: 1, message: '下载服务响应格式不匹配');
    }
  }

  Future<T> read<T>(String path, JsonObject? body, T Function(Object?) decode) async {
    final result = await call(path, body, decode);
    if (!result.isSuccess) throw EngineRequestError(result.code, result.message);
    return result.data as T;
  }

  /// 写入只发一次，Rust 等待命令执行完毕后返回最终回执。
  Future<DwResult<void>> command(JsonObject command) => call<void>('commands', {'command': command}, (body) {
    if (body case {'operation_id': [int _ || BigInt _, int _], 'phase': {'Finished': {'Ok': _}}}) return;
    throw const FormatException('命令回执未确认');
  });

  static Stream<List<int>> _connect(Uri uri, Future<void> abort) async* {
    final socket = WebSocketChannel.connect(uri);
    Future<void>? closing;
    Future<void> close() => closing ??= socket.sink.close().then<void>((_) {}).catchError((Object _) {});
    unawaited(abort.then((_) => close()));
    try {
      await socket.ready.timeout(const Duration(seconds: 8));
      await for (final data in socket.stream) {
        if (data is! List<int>) throw const FormatException('通知帧必须为二进制');
        yield data;
      }
    } finally {
      unawaited(close());
    }
  }

  Stream<TaskSignal> taskEvents(Future<void> abort) async* {
    final uri = _url('ws');
    final endpoint = uri.replace(scheme: uri.scheme == 'https' ? 'wss' : 'ws');
    await for (final bytes in _frames(endpoint, abort)) {
      final event = pb.Event.fromBuffer(bytes);
      if (!_notifications.isClosed) _notifications.add(event);
      if (event.clientId != clientId) continue;
      if (event.kind == pb.Event_Kind.READY) yield TaskSignal.ready;
      if (event.kind == pb.Event_Kind.CHANGED) yield TaskSignal.changed;
    }
  }
}
