import 'dart:math';

import 'engine_http.dart';

/// 内核按请求顺序返回每条路径的归属。所有批次完整通过后才可开始文件操作。
Future<Set<String>> readOwnedPaths(EngineHttp http, List<String> paths) async {
  const batchSize = 256;
  final owned = <String>{};
  for (var start = 0; start < paths.length; start += batchSize) {
    final batch = paths.sublist(start, min(start + batchSize, paths.length));
    final flags = await http.read('v1/tasks/owned', {'paths': batch}, (value) {
      if (value is! List || value.length != batch.length || value.any((item) => item is! bool)) {
        throw const FormatException('文件归属响应无效');
      }
      return value.cast<bool>();
    });
    for (var i = 0; i < flags.length; i++) {
      if (flags[i]) owned.add(batch[i]);
    }
  }
  return owned;
}
