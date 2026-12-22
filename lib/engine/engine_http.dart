import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models/dw_result.dart';
import 'storage_diagnostics.dart';

typedef JsonObject = Map<String, dynamic>;

enum TaskSignal { ready, changed }

/// 在跨多个步骤的业务操作中保留原始业务码。消息只供调用方展示。
class EngineRequestError extends StateError {
  EngineRequestError(this.code, super.message);
  final int code;
}

/// 复用同一个 HTTP 客户端。超时后无法判断写操作是否生效，不能自动重发。
class EngineHttp {
  EngineHttp(this._base, this._client, {this.token, this.onWarning, this.onStorageError});
  final Uri _base;
  final http.Client _client;
  // 只有本机服务使用临时令牌。Web 由同源代理鉴权。
  final String? token;
  final void Function(String)? onWarning;
  final void Function(String)? onStorageError;
  final _failures = <String, String>{};

  // 路径可能带查询参数。只记录已知操作名，错误原文和请求内容都不写入日志。
  static String _operation(String path) => switch (path.split('?').first) {
    'v1/session' => '会话状态',
    'v1/tasks/list' => '任务列表',
    'v1/tasks/changes' => '任务变更',
    'v1/tasks/inspect' => '任务详情',
    'v1/tasks/add' => '添加任务',
    'v1/tasks/owned' => '核对文件归属',
    'v1/bt/selection' => '读取文件选择',
    'v1/bt/selection/update' => '修改文件选择',
    'v1/bt/preview' => '预览种子',
    'v1/bt/trackers' => '读取 Tracker',
    'v1/bt/trackers/update' => '更新 Tracker',
    'v1/commands' => '提交命令',
    'v1/online' => '网络策略',
    'v1/network-changed' => '网络变更',
    'v1/limits' => '限速配置',
    'v1/traffic' => '传输统计',
    _ => '未知操作',
  };

  void _warn(String path, String reason) {
    final operation = _operation(path);
    // 同一接口连续报相同错误时只记第一条。
    if (_failures[operation] == reason) return;
    _failures[operation] = reason;
    onWarning?.call('[引擎 HTTP] $operation失败，$reason');
  }

  void close() => _client.close();

  Future<DwResult<T>> call<T>(String path, JsonObject? body, T Function(Object?) decode) async {
    // 禁止自动跳转，避免把本机服务的认证头发给其他地址。
    final request = http.Request(body == null ? 'GET' : 'POST', _base.resolve(path))..followRedirects = false;
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.bodyBytes = utf8.encode(jsonEncode(body));
      // loopback::MAX_BODY 在读取前拒绝超限请求。不可将明确拒绝误作回执丢失。
      if (request.bodyBytes.length > 4 * 1024 * 1024) {
        return const DwResult(code: 3, message: '管理请求超过 4 MiB，请减少文件数量或缩短保存路径');
      }
    }
    try {
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(Duration(seconds: path == 'v1/session' ? 5 : 30));
      if (response.statusCode != 200) {
        _warn(path, 'HTTP ${response.statusCode}');
        if (response.statusCode == 413) return const DwResult(code: 3, message: '管理请求过大');
        final auth = response.statusCode == 401 || response.statusCode == 403;
        return DwResult(code: auth ? 4 : 2, message: '下载服务返回 HTTP ${response.statusCode}');
      }
      // HTTP 200 只表示服务端已经响应，业务是否成功还要看 code。
      final result = jsonDecode(utf8.decode(response.bodyBytes)) as JsonObject;
      if (token != null && _base.host == '127.0.0.1') {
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
  Future<DwResult<void>> command(JsonObject command) => call<void>('v1/commands', {'command': command}, (body) {
    if (body case {'operation_id': [int _, int _], 'phase': {'Finished': {'Ok': _}}}) return;
    throw const FormatException('命令回执未确认');
  });

  /// 与普通管理请求复用同一客户端和令牌。连接建立后没有空闲超时，
  /// 取消时既要释放正在读取的流，也要中止尚未收到响应头的请求。
  Stream<TaskSignal> taskEvents(Future<void> abort) async* {
    final request = http.AbortableRequest('GET', _base.resolve('v1/tasks/events'), abortTrigger: abort)
      ..followRedirects = false
      ..headers['Accept'] = 'text/event-stream';
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    final response = await _client.send(request);
    final type = response.headers['content-type']?.split(';').first.trim().toLowerCase();
    if (response.statusCode != 200 || type != 'text/event-stream') {
      await response.stream.listen(null, onError: (Object _) {}).cancel();
      throw EngineRequestError(response.statusCode, '无法订阅任务变更');
    }
    TaskSignal? message;
    // LineSplitter 负责跨 TCP 分段及 CRLF。SSE 以空行提交，忽略注释和未完成的尾帧。
    await for (final line in response.stream.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.isEmpty) {
        if (message != null) yield message;
        message = null;
      } else if (line.startsWith('data:')) {
        message = switch (line.substring(5).trim()) {
          'ready' => TaskSignal.ready,
          'changed' => TaskSignal.changed,
          _ => throw const FormatException('未知任务事件'),
        };
      }
    }
  }
}
