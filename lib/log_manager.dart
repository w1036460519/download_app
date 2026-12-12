import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';

/// 日志级别
///
/// | 值 | 枚举    | 说明     |
/// |----|---------|----------|
/// | 0  | debug   | 调试日志 |
/// | 1  | info    | 信息日志 |
/// | 2  | warning | 警告日志 |
/// | 3  | error   | 错误日志 |
enum LogLevel {
  /// 调试日志
  debug(0, '调试日志'),

  /// 信息日志
  info(1, '信息日志'),

  /// 警告日志
  warning(2, '警告日志'),

  /// 错误日志
  error(3, '错误日志');

  final int value;
  final String description;
  const LogLevel(this.value, this.description);
}

/// 日志管理器
///
/// 统一管理应用日志输出：
/// - 按天保存日志文件，文件名格式 `log_2026-04-22.txt`
/// - 最多保留 30 天日志，启动时自动清理过期文件
/// - 调试模式：控制台 + 文件同时输出
/// - 非调试模式：仅文件输出
///
/// 使用方式：
/// ```dart
/// LogManager.instance.d('调试信息');
/// LogManager.instance.i('普通信息');
/// LogManager.instance.w('警告信息');
/// LogManager.instance.e('错误信息');
/// ```
class LogManager {
  LogManager._();

  static LogManager? _instance;

  static LogManager get instance => _instance ??= LogManager._();

  /// 日志保存根目录
  String? _logDir;

  /// 当前日志文件路径
  String? _currentLogFile;

  /// 当前日志文件对应的日期（用于判断是否需要切换文件）
  String? _currentLogDate;

  /// 当前日志文件的 IOSink（保持打开，高效写入）
  IOSink? _sink;

  /// 日志保留天数
  static const int _maxRetentionDays = 30;

  /// 日志文件名前缀
  static const String _logFilePrefix = 'log_';

  /// 日志文件名后缀
  static const String _logFileSuffix = '.txt';

  /// 日志子目录
  static const String _logSubDir = 'application/logs';

  /// 是否已初始化
  bool _initialized = false;

  /// 是否为调试模式
  bool get _isDebugMode => kDebugMode;

  /// 初始化日志管理器
  ///
  /// 必须在 WidgetsFlutterBinding.ensureInitialized() 之后调用
  Future<void> initialize() async {
    if (_initialized) return;

    // 获取日志保存目录
    final documents = await getApplicationDocumentsDirectory();
    _logDir = join(documents.path, _logSubDir);

    // 确保目录存在
    final dir = Directory(_logDir!);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    // 清理过期日志
    await _cleanExpiredLogs();

    // 打开当天的日志文件
    await _ensureLogFile();

    _initialized = true;

    i('LogManager 初始化完成, 日志目录: $_logDir');
  }

  /// 确保当前日期的日志文件已准备好
  Future<void> _ensureLogFile() async {
    final today = _dateString(DateTime.now());
    if (_currentLogDate == today && _sink != null) return;

    // 关闭旧的 sink
    await _sink?.flush();
    await _sink?.close();
    _sink = null;

    _currentLogDate = today;
    _currentLogFile = join(_logDir!, '$_logFilePrefix$today$_logFileSuffix');

    // 以追加模式打开 IOSink
    final file = File(_currentLogFile!);
    _sink = file.openWrite(mode: FileMode.append);
  }

  /// 清理过期日志文件（超过 _maxRetentionDays 天）
  Future<void> _cleanExpiredLogs() async {
    if (_logDir == null) return;

    final dir = Directory(_logDir!);
    if (!await dir.exists()) return;

    final now = DateTime.now();
    final cutoffDate = DateTime.utc(now.year, now.month, now.day).subtract(const Duration(days: _maxRetentionDays - 1));

    await for (final entity in dir.list()) {
      if (entity is File) {
        final fileName = basename(entity.path);
        if (fileName.startsWith(_logFilePrefix) && fileName.endsWith(_logFileSuffix)) {
          // 从文件名提取日期: log_2026-04-22.txt -> 2026-04-22
          final dateStr = fileName.substring(_logFilePrefix.length, fileName.length - _logFileSuffix.length);
          try {
            final fileDate = DateTime.parse('${dateStr}T00:00:00Z');
            if (fileDate.isBefore(cutoffDate)) {
              await entity.delete();
            }
          } catch (_) {
            // 文件名格式不匹配，忽略
          }
        }
      }
    }
  }

  // ========== 日志输出方法 ==========

  /// 输出 DEBUG 级别日志
  ///
  /// [time] 可选日志时间戳；为 null 时使用当前时间（[DateTime.now()]）。
  void d(String message, {DateTime? time}) => _log(LogLevel.debug, message, time: time);

  /// 输出 INFO 级别日志
  ///
  /// [time] 可选日志时间戳；为 null 时使用当前时间（[DateTime.now()]）。
  void i(String message, {DateTime? time}) => _log(LogLevel.info, message, time: time);

  /// 输出 WARNING 级别日志
  ///
  /// [time] 可选日志时间戳；为 null 时使用当前时间（[DateTime.now()]）。
  void w(String message, {DateTime? time}) => _log(LogLevel.warning, message, time: time);

  /// 输出 ERROR 级别日志
  ///
  /// [time] 可选日志时间戳；为 null 时使用当前时间（[DateTime.now()]）。
  void e(String message, {DateTime? time}) => _log(LogLevel.error, message, time: time);

  /// 核心日志输出
  ///
  /// [time] 为 null 时取 [DateTime.now()]，非 null 时使用传入值（用于保留原始时间戳，
  /// 例如来自 FFI 回调的 Unix 毫秒时间戳）。
  void _log(LogLevel level, String message, {DateTime? time}) {
    final now = DateTime.now();
    final timestamp = time ?? now;
    final today = _dateString(now);

    // 检测跨天，异步切换日志文件（需确保 _logDir 已初始化）
    if (_currentLogDate != today && _logDir != null) {
      _switchToNewDay(today);
    }

    final timeStr =
        '${timestamp.year}-'
        '${timestamp.month.toString().padLeft(2, '0')}-'
        '${timestamp.day.toString().padLeft(2, '0')} '
        '${timestamp.hour.toString().padLeft(2, '0')}:'
        '${timestamp.minute.toString().padLeft(2, '0')}:'
        '${timestamp.second.toString().padLeft(2, '0')}.'
        '${timestamp.millisecond.toString().padLeft(3, '0')}';

    final levelStr = _levelToString(level);
    final logLine = '[$timeStr] [$levelStr] $message';

    // 调试模式：控制台 + 文件
    // 非调试模式：仅文件
    if (_isDebugMode) {
      // 使用 kDebugMode 判断，不需要手动传参
      debugPrintSynchronously(logLine);
    }

    _writeToFile(logLine);
  }

  /// 打开当天的文件后再写日志，旧文件的关闭和过期清理放在后台。
  void _switchToNewDay(String newDate) {
    final file = File(join(_logDir!, '$_logFilePrefix$newDate$_logFileSuffix'));
    final IOSink next;
    try {
      next = file.openWrite(mode: FileMode.append);
    } catch (_) {
      return;
    }
    final oldSink = _sink;
    _sink = next;
    _currentLogDate = newDate;
    _currentLogFile = file.path;

    unawaited(
      Future(() async {
        try {
          await oldSink?.flush();
          await oldSink?.close();
          await _cleanExpiredLogs();
        } catch (_) {
          // 清理失败不影响日志写入。
        }
      }),
    );
  }

  /// 写入日志文件（通过 IOSink）
  void _writeToFile(String line) {
    if (_sink == null) return;

    try {
      _sink!.writeln(line);
    } catch (_) {
      // 日志写入失败不应影响业务逻辑
    }
  }

  /// 格式化日期为字符串
  String _dateString(DateTime dt) =>
      '${dt.year}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';

  /// 日志级别转字符串
  String _levelToString(LogLevel level) {
    switch (level) {
      case LogLevel.debug:
        return 'DEBUG';
      case LogLevel.info:
        return 'INFO ';
      case LogLevel.warning:
        return 'WARN ';
      case LogLevel.error:
        return 'ERROR';
    }
  }

  /// 销毁
  void destroy() async {
    await _sink?.flush();
    await _sink?.close();
    _sink = null;
    _currentLogFile = null;
    _currentLogDate = null;
    _logDir = null;
    _initialized = false;
    _instance = null;
  }
}
