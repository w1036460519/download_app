import 'package:flutter/services.dart' show MethodChannel;

Future<String> graphicsAdapterInfo() async {
  try {
    final info = await const MethodChannel('leopard/graphics').invokeMethod<String>('adapterInfo');
    if (info != null && info.isNotEmpty) return info;
    return 'adapter=unknown software=unknown reason=empty_reply';
  } catch (error) {
    // 诊断失败不能阻塞启动，也不能据此断定已回退软件渲染。
    return 'adapter=unknown software=unknown reason=${error.runtimeType}';
  }
}
