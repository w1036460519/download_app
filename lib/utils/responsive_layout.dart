import 'package:cupertino_ui/cupertino_ui.dart';

/// 屏幕断点定义（Material 三段式）
///
/// - 紧凑: < 600px — 无侧栏，底部导航
/// - 中等: 600-940px — 紧凑侧栏（图标+文字）
/// - 展开: >= 940px — 展开侧栏
class ScreenBreakpoints {
  /// 侧边栏显示断点（Flutter 官方推荐）
  static const double sidebar = 600;

  /// 展开态侧栏断点（Material 三段式：600-940 紧凑侧栏，>=940 展开侧栏）
  static const double medium = 940;

  /// 按宽度归类屏幕类型
  static ScreenType typeOf(double width) {
    if (width < sidebar) {
      return ScreenType.compact;
    }
    if (width < medium) {
      return ScreenType.medium;
    }
    return ScreenType.expanded;
  }

  /// 是否展示侧边栏
  static bool hasSidebar(double width) => width >= sidebar;

  /// 是否为移动端（小于 600px）
  static bool isMobile(double width) => width < sidebar;
}

/// 屏幕类型枚举（Material 三段式）
enum ScreenType {
  /// 紧凑（< 600px）：无侧栏，底部导航
  compact,

  /// 中等（600-940px）：紧凑侧栏，图标+文字紧凑排列
  medium,

  /// 展开（>= 940px）：展开侧栏，整行图标+文字
  expanded,
}

/// 响应式构建器
///
/// 根据可用宽度自动切换三段式布局，窗口尺寸变化时动态重建：
///
/// ```dart
/// ResponsiveBuilder(
///   builder: (context, screenType) {
///     return switch (screenType) {
///       ScreenType.compact => MobileLayout(),
///       ScreenType.medium => CompactRailLayout(),
///       ScreenType.expanded => ExtendedRailLayout(),
///     };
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
        return builder(context, ScreenBreakpoints.typeOf(constraints.maxWidth));
      },
    );
  }
}

/// 响应式属性选择器
///
/// 根据屏幕宽度（是否有侧边栏）返回不同属性值
class ResponsiveValue {
  /// 当前屏幕类型（三档），统一入口
  static ScreenType screenType(BuildContext context) {
    return ScreenBreakpoints.typeOf(MediaQuery.sizeOf(context).width);
  }

  /// 根据屏幕类型选择属性值
  static T select<T>(
    BuildContext context, {
    required T mobile,
    required T desktop,
  }) {
    return screenType(context) == ScreenType.compact ? mobile : desktop;
  }

  /// 当前屏幕是否展示侧边栏（>= 600px）
  static bool hasSidebar(BuildContext context) {
    return screenType(context) != ScreenType.compact;
  }

  /// 当前是否为桌面端（hasSidebar 别名，兼容旧用法）
  static bool isDesktop(BuildContext context) => hasSidebar(context);

  /// 当前是否为移动端
  static bool isMobile(BuildContext context) => !hasSidebar(context);
}

/// 屏幕类型提供者（InheritedWidget）
///
/// 在应用顶层使用 [ScreenTypeProvider] 包裹，内部通过 [LayoutBuilder] 监听窗口变化，
/// 子组件通过 [ScreenTypeProvider.of] 获取当前 screenType，无需重复计算。
///
/// 使用示例：
/// ```dart
/// // 顶层包裹
/// ScreenTypeProvider(
///   child: MyApp(),
/// )
///
/// // 子组件获取
/// final screenType = ScreenTypeProvider.of(context);
/// ```
class ScreenTypeProvider extends StatefulWidget {
  final Widget child;

  const ScreenTypeProvider({required this.child, super.key});

  /// 获取当前屏幕类型（自动响应窗口变化）
  static ScreenType of(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_ScreenTypeInherited>()!
        .screenType;
  }

  @override
  State<ScreenTypeProvider> createState() => _ScreenTypeProviderState();
}

class _ScreenTypeProviderState extends State<ScreenTypeProvider> {
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final screenType = ScreenBreakpoints.typeOf(constraints.maxWidth);
        return _ScreenTypeInherited(
          screenType: screenType,
          child: widget.child,
        );
      },
    );
  }
}

class _ScreenTypeInherited extends InheritedWidget {
  final ScreenType screenType;

  const _ScreenTypeInherited({required this.screenType, required super.child});

  @override
  bool updateShouldNotify(_ScreenTypeInherited oldWidget) {
    return screenType != oldWidget.screenType;
  }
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
