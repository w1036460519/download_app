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
  DateTime? _retryAfter;

  /// 日志保留天数
  static const int _maxRetentionDays = 30;
  static const int _maxLogBytes = 32 * 1024 * 1024;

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
    if (kIsWeb || _initialized) return;

    // 获取日志保存目录
    final documents = await getApplicationDocumentsDirectory();
    _logDir = join(documents.path, _logSubDir);

    // 确保目录存在
    try {
      final dir = Directory(_logDir!);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      await pruneLogs(dir, DateTime.now());
      await _ensureLogFile();
    } on FileSystemException catch (error) {
      _logUnavailable(error);
    }

    _initialized = true;

    i('[日志] 初始化完成');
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
    _sink = _open(file);
  }

  // 磁盘写满也可能影响日志文件。IOSink 的异步错误通过 done 返回。
  IOSink _open(File file) {
    final sink = file.openWrite(mode: FileMode.append);
    _retryAfter = null;
    unawaited(
      sink.done.then<void>(
        (_) {},
        onError: (Object error) {
          if (identical(_sink, sink)) _logUnavailable(error);
        },
      ),
    );
    return sink;
  }

  void _logUnavailable(Object error) {
    _sink = null;
    _retryAfter = DateTime.now().add(const Duration(seconds: 30));
    final code = error is FileSystemException ? error.osError?.errorCode : null;
    debugPrint('[日志] 写入暂不可用 type=${error.runtimeType} osCode=$code');
  }

  /// 按日期从新到旧保留日志。当天文件计入容量，但写入期间不截断。
  @visibleForTesting
  static Future<void> pruneLogs(Directory directory, DateTime now) async {
    final today = _dateString(now);
    final cutoff = _dateString(DateTime.utc(now.year, now.month, now.day - _maxRetentionDays + 1));
    final files = <({File file, String date})>[];
    try {
      await for (final entry in directory.list(followLinks: false)) {
        if (entry is! File) continue;
        final name = basename(entry.path);
        if (!name.startsWith(_logFilePrefix) || !name.endsWith(_logFileSuffix)) continue;
        final date = name.substring(_logFilePrefix.length, name.length - _logFileSuffix.length);
        final parsed = DateTime.tryParse(date);
        if (parsed != null && _dateString(parsed) == date && date.compareTo(today) <= 0) {
          files.add((file: entry, date: date));
        }
      }
      files.sort((a, b) => b.date.compareTo(a.date));
      var bytes = 0;
      for (final (:file, :date) in files) {
        bytes += await file.length();
        if (date == today) continue;
        if (date.compareTo(cutoff) < 0 || bytes > _maxLogBytes) {
          await file.delete();
        }
      }
    } on FileSystemException catch (error) {
      if (kDebugMode) debugPrint('[日志] 清理失败 type=${error.runtimeType} osCode=${error.osError?.errorCode}');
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
  /// 例如下载引擎记录的 Unix 毫秒时间戳）。
  void _log(LogLevel level, String message, {DateTime? time}) {
    final now = DateTime.now();
    final timestamp = time ?? now;
    final today = _dateString(now);

    // 检测跨天，异步切换日志文件（需确保 _logDir 已初始化）
    if ((_currentLogDate != today || _sink == null) && _logDir != null && !(_retryAfter?.isAfter(now) ?? false)) {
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

    if (!kIsWeb) _writeToFile(logLine);
  }

  /// 打开当天的文件后再写日志，旧文件的关闭和过期清理放在后台。
  void _switchToNewDay(String newDate) {
    final file = File(join(_logDir!, '$_logFilePrefix$newDate$_logFileSuffix'));
    final IOSink next;
    try {
      next = _open(file);
    } catch (error) {
      _logUnavailable(error);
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
          await pruneLogs(Directory(_logDir!), DateTime.now());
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
    } catch (error) {
      _logUnavailable(error);
    }
  }

  /// 格式化日期为字符串
  static String _dateString(DateTime dt) =>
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
  Future<void> destroy() async {
    final sink = _sink;
    try {
      await sink?.close();
    } on FileSystemException catch (error) {
      if (identical(_sink, sink)) _logUnavailable(error);
    }
    _sink = null;
    _currentLogFile = null;
    _currentLogDate = null;
    _logDir = null;
    _initialized = false;
    _instance = null;
  }
}
