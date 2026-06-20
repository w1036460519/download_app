import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// macOS 窗口原生操作通道
class WindowChannel {
  WindowChannel._();

  static const _channel = MethodChannel('com.download.app/window');

  /// 设置 macOS 标题栏外观
  /// [isDark] true=深色标题栏, false=浅色标题栏
  static Future<void> setTitleBarAppearance(bool isDark) async {
    if (!Platform.isMacOS) return;

    try {
      await _channel.invokeMethod<void>('setTitleBarAppearance', isDark);
    } on PlatformException catch (e) {
      debugPrint('设置标题栏外观失败: ${e.message}');
    }
  }
}
