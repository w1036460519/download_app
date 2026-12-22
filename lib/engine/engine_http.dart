import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models/dw_result.dart';
import 'storage_diagnostics.dart';

typedef JsonObject = Map<String, dynamic>;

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
    'v1/tasks' => '任务列表',
    'v1/tasks/detail' => '任务详情',
    'v1/tasks/add' => '添加任务',
    'v1/tasks/restore' => '恢复任务',
    'v1/tasks/retry-http' => '重试下载',
    'v1/bt/files' => '读取种子',
    'v1/bt/bind' => '绑定种子',
    'v1/commands' => '提交命令',
    'v1/operations' => '查询回执',
    'v1/online' => '网络策略',
    'v1/network-changed' => '网络变更',
    'v1/limits' => '限速配置',
    'v1/traffic' => '传输统计',
    _ => '未知操作',
  };

  void _warn(String path, String reason) {
    final operation = _operation(path);
    // 断线时每半秒都会重试，同一接口连续报相同错误时只记第一条。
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
    }
    try {
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(Duration(seconds: path == 'v1/session' ? 5 : 30));
      if (response.statusCode != 200) {
        _warn(path, 'HTTP ${response.statusCode}');
        final auth = response.statusCode == 401 || response.statusCode == 403;
        return DwResult(code: auth ? 4 : 2, message: '下载服务返回 HTTP ${response.statusCode}');
      }
      // HTTP 200 只表示服务端已经响应，业务是否成功还要看 code。
      final result = jsonDecode(utf8.decode(response.bodyBytes)) as JsonObject;
      if (token != null && _base.host == '127.0.0.1') {
        logStorageEvents(result['storage_events'], onWarning, onStorageError);
      }
      final code = result['code'] as int;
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

  Future<DwResult<void>> command(JsonObject command, {Duration timeout = const Duration(seconds: 30)}) async {
    final timer = Stopwatch()..start();
    var response = await call('v1/commands', {'command': command}, (v) => v as JsonObject);
    Object? operation;
    while (response.isSuccess) {
      final body = response.data!;
      final id = body['operation_id'];
      if (id is! List ||
          id.length != 2 ||
          !id.every((n) => n is int) ||
          (operation != null && jsonEncode(id) != jsonEncode(operation))) {
        return const DwResult(code: 1, message: '命令回执编号异常');
      }
      operation = id;
      final phase = body['phase'];
      if (phase case {'Finished': {'Ok': _}}) return const DwResult(code: 0);
      if (phase case {'Finished': {'Err': final reason}}) {
        return DwResult(code: 5, message: '操作失败 $reason');
      }
      if (phase != 'Accepted' && phase != 'Draining') {
        return const DwResult(code: 5, message: '操作结果未确认，请刷新任务状态');
      }
      if (timer.elapsed >= timeout) return const DwResult(code: 2, message: '等待操作回执超时，请刷新任务状态');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      response = await call('v1/operations', {'operation_id': id}, (v) => v as JsonObject);
    }
    return DwResult(code: response.code, message: response.message);
  }
}

/// v1 返回当前任务快照。一次只允许一个读取请求，失败时保留已显示的任务。
class TaskPoller<T> {
  TaskPoller(this.load, this.key, this.deleted, this.onChange, this.onReload, this.onWarning, {this.changed});
  final bool Function(T, T)? changed;
  final Future<List<T>> Function() load;
  final Object Function(T) key;
  final T Function(T) deleted;
  final void Function(T) onChange;
  final void Function(List<T>) onReload;
  final void Function(String)? onWarning;
  Timer? _timer;
  Map<Object, T> _previous = {};
  bool _stopped = false;
  bool _failed = false;

  Future<void> start() async {
    final items = await load();
    if (_stopped) return;
    _previous = {for (final item in items) key(item): item};
    onReload(items);
    _schedule();
  }

  void _schedule() {
    if (!_stopped) _timer = Timer(Duration(milliseconds: _previous.isEmpty ? 1000 : 600), _tick);
  }

  Future<void> _tick() async {
    try {
      final items = await load();
      if (_stopped) return;
      final next = {for (final item in items) key(item): item};
      for (final old in _previous.entries) {
        if (_stopped) return;
        if (!next.containsKey(old.key)) onChange(deleted(old.value));
      }
      for (final item in items) {
        if (_stopped) return;
        final old = _previous[key(item)];
        if (old == null || changed == null || changed!(item, old)) onChange(item);
      }
      _previous = next;
      _failed = false;
    } catch (e) {
      if (!_stopped && !_failed) onWarning?.call('[任务同步] 同步失败 type=${e.runtimeType}');
      _failed = true;
    } finally {
      _schedule();
    }
  }

  void stop() {
    _stopped = true;
    _timer?.cancel();
  }
}
