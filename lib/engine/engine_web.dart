import 'package:http/http.dart' as http;

import '../log_manager.dart';
import 'engine_http.dart';

/// Web 连接已经运行的服务，由同源代理鉴权。关闭页面时不停止远端引擎。
class EngineHost {
  String? get runtime => null;
  void initialize() {}
  Future<EngineHttp> start(Map<String, dynamic> config) async =>
      EngineHttp(Uri.base.resolve('/api/'), http.Client(), onWarning: LogManager.instance.w);
  void stop() {}
}
