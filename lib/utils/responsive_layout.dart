import 'package:flutter/cupertino.dart';

/// 屏幕断点定义
///
/// Flutter 官方推荐断点：
/// - 移动端: < 600px — 不展示侧边栏
/// - 桁面端: >= 600px — 展示侧边栏
class ScreenBreakpoints {
  /// 侧边栏显示断点（Flutter 官方推荐）
  static const double sidebar = 600;

  /// 是否展示侧边栏
  static bool hasSidebar(double width) => width >= sidebar;

  /// 是否为移动端（小于 600px）
  static bool isMobile(double width) => width < sidebar;
}

/// 屏幕类型枚举
enum ScreenType {
  /// 移动端（无侧边栏）
  mobile,

  /// 桁面端（有侧边栏）
  desktop,
}

/// 响应式构建器
///
/// 根据屏幕宽度自动切换布局：
/// - 移动端 (< 600px)：无侧边栏布局
/// - 桁面端 (>= 600px)：有侧边栏布局
///
/// 使用示例：
/// ```dart
/// ResponsiveBuilder(
///   builder: (context, screenType) {
///     switch (screenType) {
///       case ScreenType.mobile:
///         return MobileLayout();
///       case ScreenType.desktop:
///         return DesktopLayout();
///     }
///   },
/// )
/// ```
class ResponsiveBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, ScreenType screenType) builder;

  const ResponsiveBuilder({required this.builder, super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final screenType = ScreenBreakpoints.hasSidebar(width)
            ? ScreenType.desktop
            : ScreenType.mobile;
        return builder(context, screenType);
      },
    );
  }
}

/// 响应式属性选择器
///
/// 根据屏幕宽度（是否有侧边栏）返回不同属性值
class ResponsiveValue {
  /// 根据屏幕类型选择属性值
  static T select<T>(
    BuildContext context, {
    required T mobile,
    required T desktop,
  }) {
    return hasSidebar(context) ? desktop : mobile;
  }

  /// 当前屏幕是否展示侧边栏（>= 600px）
  static bool hasSidebar(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return ScreenBreakpoints.hasSidebar(width);
  }

  /// 当前是否为桌面端（hasSidebar 别名，兼容旧用法）
  static bool isDesktop(BuildContext context) => hasSidebar(context);

  /// 当前是否为移动端
  static bool isMobile(BuildContext context) => !hasSidebar(context);
}

/// 自适应间距常量
///
/// 根据是否有侧边栏返回不同间距値
class AdaptiveSpacing {
  static double xs(BuildContext context) =>
      ResponsiveValue.select(context, mobile: 4.0, desktop: 3.0);
  static double sm(BuildContext context) =>
      ResponsiveValue.select(context, mobile: 8.0, desktop: 6.0);
  static double md(BuildContext context) =>
      ResponsiveValue.select(context, mobile: 16.0, desktop: 12.0);
  static double lg(BuildContext context) =>
      ResponsiveValue.select(context, mobile: 24.0, desktop: 16.0);
  static double xl(BuildContext context) =>
      ResponsiveValue.select(context, mobile: 32.0, desktop: 24.0);
}

/// 自适应字体大小
class AdaptiveFontSize {
  static double small(BuildContext context) =>
      ResponsiveValue.select(context, mobile: 13.0, desktop: 12.0);
  static double medium(BuildContext context) =>
      ResponsiveValue.select(context, mobile: 16.0, desktop: 14.0);
  static double large(BuildContext context) =>
      ResponsiveValue.select(context, mobile: 20.0, desktop: 17.0);
  static double xLarge(BuildContext context) =>
      ResponsiveValue.select(context, mobile: 24.0, desktop: 20.0);
}
