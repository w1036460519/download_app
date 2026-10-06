import 'dart:io';

import '../log_manager.dart';

/// 系统文件管理器 / 默认程序调用工具
///
/// 桌面三端各有自己的命令行入口，统一在此收口：
/// - macOS：`open`（带 `-R` 参数为在 Finder 中定位）
/// - Windows：`explorer`（`/select,` 为定位）
/// - Linux：`xdg-open`（无定位能力，退化为打开父目录）
///
/// 移动端无等价能力，[isSupported] 返回 false，调用方应据此隐藏入口。
class RevealUtil {
  RevealUtil._();

  /// 当前平台是否支持调起系统文件管理器
  static bool get isSupported =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  /// 用系统默认程序打开文件或目录
  ///
  /// 返回 false 表示路径不存在或命令调用失败。
  static Future<bool> openPath(String path) async {
    if (!isSupported || path.isEmpty) return false;
    if (!_exists(path)) {
      LogManager.instance.e('打开失败，路径不存在: $path');
      return false;
    }
    if (Platform.isMacOS) return _run('open', [path]);
    if (Platform.isWindows) return _run('explorer', [path]);
    return _run('xdg-open', [path]);
  }

  /// 在系统文件管理器中定位并选中该文件
  ///
  /// Linux 无选中能力，退化为打开其父目录。
  static Future<bool> revealInFolder(String path) async {
    if (!isSupported || path.isEmpty) return false;
    if (!_exists(path)) {
      LogManager.instance.e('定位失败，路径不存在: $path');
      return false;
    }
    if (Platform.isMacOS) return _run('open', ['-R', path]);
    // explorer 定位语法要求 `/select,` 与路径同属一个参数
    if (Platform.isWindows) return _run('explorer', ['/select,$path']);
    return _run('xdg-open', [_parentOf(path)]);
  }

  /// 路径是否存在（文件或目录任一存在即视为存在）
  static bool _exists(String path) =>
      File(path).existsSync() || Directory(path).existsSync();

  /// 取父目录；已是根路径时原样返回
  static String _parentOf(String path) {
    final parent = File(path).parent.path;
    return parent.isEmpty ? path : parent;
  }

  /// 执行命令，非 0 退出码视为失败
  ///
  /// explorer 定位成功时也可能返回非 0 退出码，故 Windows 下不校验退出码。
  static Future<bool> _run(String executable, List<String> args) async {
    try {
      final result = await Process.run(executable, args);
      if (Platform.isWindows) return true;
      if (result.exitCode != 0) {
        LogManager.instance.e(
          '$executable 调用失败（exit=${result.exitCode}）: ${result.stderr}',
        );
        return false;
      }
      return true;
    } catch (e) {
      LogManager.instance.e('$executable 调用异常: $e');
      return false;
    }
  }
}
