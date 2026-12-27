import 'package:http/http.dart' as http;

import '../log_manager.dart';
import 'engine_http.dart';
import 'protocol_codec.dart';

/// Web 连接已经运行的服务，使用同源路径。关闭页面时不停止远端引擎。
class EngineHost {
  String? get runtime => null;
  void initialize() {}
  Future<EngineHttp> start(Map<String, dynamic> config) async {
    final base = Uri.base.resolve('/');
    final client = http.Client();
    try {
      final reply = await client.get(base.resolve('api/host')).timeout(const Duration(seconds: 10));
      if (reply.statusCode != 200) throw StateError('无法获取设备信息');
      final id = decodeReply(reply.bodyBytes)['data'] as String;
      return EngineHttp(base, client, clientId: id, onWarning: LogManager.instance.w);
    } catch (_) {
      client.close();
      rethrow;
    }
  }

  void stop() {}
}
