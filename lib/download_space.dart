import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'log_manager.dart';

/// 任务栏显示最近一次检查的下载目录。切换标签会重建任务页，容量随应用会话保留。
abstract final class DownloadSpace {
  static const _channel = MethodChannel('leopard/disk_space');
  static final current = ValueNotifier<({String directory, int? bytes})>((directory: '', bytes: null));
  static int _request = 0;

  // 新建种子任务时只预览所选盘的容量，用户取消后不影响任务栏。
  static Future<int?> read(String directory) async {
    if (kIsWeb || directory.isEmpty) return null;
    try {
      return await _channel.invokeMethod<int>('availableBytes', directory);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      LogManager.instance.w('[磁盘] 无法读取下载目录的可用空间');
      return null;
    }
  }

  /// 启动时查默认目录。添加成功后，查这批任务实际选用的目录。
  static Future<void> refresh(String directory) async {
    if (kIsWeb || directory.isEmpty) return;
    final request = ++_request;
    if (current.value.directory != directory) current.value = (directory: directory, bytes: null);
    final bytes = await read(directory);
    // 即使两次都选了同一目录，较慢的旧请求也不能覆盖新结果。
    if (request == _request) current.value = (directory: directory, bytes: bytes);
  }
}
