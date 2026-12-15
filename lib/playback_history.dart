import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'log_manager.dart';

typedef PlaybackRecord = ({int positionMs, int durationMs});

/// 文件管理和任务详情共用本机播放记录。
class PlaybackHistory {
  static final instance = PlaybackHistory();
  static const _key = 'playback_history_v1';
  final _records = <String, PlaybackRecord>{};
  SharedPreferences? _preferences;
  String? _documents;
  Future<void> _pending = Future.value();

  Future<void> initialize(String documents) async {
    final prefs = await SharedPreferences.getInstance();
    _preferences = prefs;
    _documents = p.normalize(documents);
    _records.clear();
    final raw = prefs.getString(_key);
    if (raw == null) return;
    final restored = _decode(raw);
    if (restored == null) {
      LogManager.instance.w('[播放器] 读取播放记录失败，记录格式错误');
      return;
    }
    _records.addAll(restored);
  }

  static Map<String, PlaybackRecord>? _decode(String raw) {
    final records = <String, PlaybackRecord>{};
    try {
      final entries = jsonDecode(raw);
      if (entries is! Map<String, dynamic>) return null;
      for (final entry in entries.entries) {
        if (entry.value case [int position, int duration] when duration > 0 && position >= 0 && position <= duration) {
          records[entry.key] = (positionMs: position, durationMs: duration);
        }
      }
    } on FormatException {
      return null;
    }
    return records;
  }

  // iOS 容器前缀可能变化，沙盒内只保留相对路径。大小用于区分同名替换文件。
  String _id(String path, int size) {
    final root = _documents;
    final normalized = p.normalize(path);
    if (root != null && p.isWithin(root, normalized)) {
      final relative = p.relative(normalized, from: root);
      return '$size:document/$relative';
    }
    return '$size:absolute/$normalized';
  }

  PlaybackRecord? lookup(String path, int size) => path.isEmpty ? null : _records[_id(path, size)];

  int resumeMs(String path, int size) {
    final record = lookup(path, size);
    if (record == null || record.positionMs >= record.durationMs) return 0;
    return record.positionMs;
  }

  // 同步更新内存，串行写入最近 200 条记录。
  Future<void> save(String path, int size, int positionMs, int durationMs) {
    final prefs = _preferences;
    if (prefs == null || path.isEmpty || durationMs <= 0) return _pending;
    final id = _id(path, size);
    final record = (positionMs: positionMs.clamp(0, durationMs), durationMs: durationMs);
    if (_records[id] == record || (record.positionMs == 0 && !_records.containsKey(id))) return _pending;
    _records.remove(id);
    _records[id] = record;
    while (_records.length > 200) {
      _records.remove(_records.keys.first);
    }
    return _pending = _pending.then((_) async {
      try {
        final json = jsonEncode(_records.map((key, value) => MapEntry(key, [value.positionMs, value.durationMs])));
        if (!await prefs.setString(_key, json)) throw StateError('写入失败');
      } catch (error) {
        LogManager.instance.w('[播放器] 保存播放记录失败 $error');
      }
    });
  }
}
