import 'package:cupertino_ui/cupertino_ui.dart';

import 'task_file_info.dart';
import '../task_status.dart';

/// 任务状态视觉样式
///
/// 状态色属于组件层语义，不进全局主题（全局主题只负责色调）。
/// 全部取值均对齐 Apple HIG System Colors，且随明暗自动切换：
/// - downloading / error 取自色槽，而这两个色槽已在全局主题中覆盖为
///   HIG systemBlue / systemRed，故此处无需重复定义；
/// - 绿 / 橙 / 青 / 灰无对应色槽，直接取 HIG 亮暗成对值，
///   按 ColorScheme.brightness 选取。
///
/// 色值来源：https://developer.apple.com/design/human-interface-guidelines/color
class TaskStatusStyle {
  const TaskStatusStyle._();

  // ------ Apple HIG System Colors（亮 / 暗成对）------

  /// Green — 已完成
  static const Color _green = Color(0xFF34C759);
  static const Color _greenDark = Color(0xFF30D158);

  /// Orange — 暂停
  static const Color _orange = Color(0xFFFF8D28);
  static const Color _orangeDark = Color(0xFFFF9230);

  /// Teal — 解析中
  static const Color _teal = Color(0xFF00C3D0);
  static const Color _tealDark = Color(0xFF00D2E0);

  /// Gray — 队列等待 / 失效 / 删除中（HIG systemGray 亮暗同值）
  static const Color _gray = Color(0xFF8E8E93);

  /// 任务状态对应色
  ///
  /// [context] 用于解析 Cupertino 动态颜色。
  static Color of(TaskStatus status, BuildContext context) {
    final isDark = CupertinoTheme.of(context).brightness == Brightness.dark;
    final primaryColor = CupertinoTheme.of(context).primaryColor;
    final systemRedColor = CupertinoColors.systemRed.resolveFrom(context);
    return switch (status) {
      TaskStatus.downloading => primaryColor,
      TaskStatus.error => systemRedColor,
      TaskStatus.fail => systemRedColor,
      TaskStatus.queued => _gray,
      TaskStatus.completed => isDark ? _greenDark : _green,
      TaskStatus.paused => isDark ? _orangeDark : _orange,
      TaskStatus.resolving => isDark ? _tealDark : _teal,
      TaskStatus.parsed => isDark ? _tealDark : _teal,
      TaskStatus.invalidated => _gray,
      TaskStatus.deleting => _gray,
    };
  }

  /// 任务内单个文件的状态对应色
  static Color ofFile(FileStatus status, BuildContext context) {
    final isDark = CupertinoTheme.of(context).brightness == Brightness.dark;
    final systemRedColor = CupertinoColors.systemRed.resolveFrom(context);
    return switch (status) {
      FileStatus.downloaded => isDark ? _greenDark : _green,
      FileStatus.invalid => systemRedColor,
      FileStatus.notDownloaded => CupertinoColors.secondaryLabel.resolveFrom(
        context,
      ),
    };
  }
}
