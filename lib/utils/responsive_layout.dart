import 'package:flutter/cupertino.dart';

/// 屏幕断点定义
///
/// 用于区分不同设备类型的屏幕宽度阈值：
/// - 移动端: < 600px (手机)
/// - 平板端: 600-900px (iPad/小屏平板)
/// - 桌面端: >= 900px (macOS/Windows/Linux)
class ScreenBreakpoints {
  /// 移动端最大宽度
  static const double mobile = 600;
  
  /// 平板端最大宽度
  static const double tablet = 900;
  
  /// 判断是否为移动端
  static bool isMobile(double width) => width < mobile;
  
  /// 判断是否为平板端
  static bool isTablet(double width) => width >= mobile && width < tablet;
  
  /// 判断是否为桌面端
  static bool isDesktop(double width) => width >= tablet;
}

/// 屏幕类型枚举
enum ScreenType {
  /// 移动端（手机）
  mobile,
  
  /// 平板端
  tablet,
  
  /// 桌面端
  desktop,
}

/// 响应式构建器
///
/// 根据屏幕宽度自动切换布局，支持三级断点：
/// - 移动端: 底部 TabBar + 单列内容
/// - 平板端: 窄侧边栏 + 主内容
/// - 桌面端: 宽侧边栏 + 主内容 + 可选详情面板
///
/// 使用示例：
/// ```dart
/// ResponsiveBuilder(
///   builder: (context, screenType) {
///     switch (screenType) {
///       case ScreenType.mobile:
///         return MobileLayout();
///       case ScreenType.tablet:
///         return TabletLayout();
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
        final screenType = _getScreenType(width);
        return builder(context, screenType);
      },
    );
  }
  
  ScreenType _getScreenType(double width) {
    if (width < ScreenBreakpoints.mobile) {
      return ScreenType.mobile;
    } else if (width < ScreenBreakpoints.tablet) {
      return ScreenType.tablet;
    } else {
      return ScreenType.desktop;
    }
  }
}

/// 响应式值选择器
///
/// 根据不同屏幕类型返回不同的值，常用于字体大小、间距等数值适配。
///
/// 使用示例：
/// ```dart
/// fontSize: ResponsiveValue.select(
///   context,
///   mobile: 16.0,
///   tablet: 15.0,
///   desktop: 14.0,
/// ),
/// ```
class ResponsiveValue {
  /// 根据屏幕类型选择值
  static T select<T>(
    BuildContext context, {
    required T mobile,
    required T tablet,
    required T desktop,
  }) {
    final width = MediaQuery.sizeOf(context).width;
    
    if (width < ScreenBreakpoints.mobile) {
      return mobile;
    } else if (width < ScreenBreakpoints.tablet) {
      return tablet;
    } else {
      return desktop;
    }
  }
  
  /// 获取当前屏幕类型
  static ScreenType of(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    
    if (width < ScreenBreakpoints.mobile) {
      return ScreenType.mobile;
    } else if (width < ScreenBreakpoints.tablet) {
      return ScreenType.tablet;
    } else {
      return ScreenType.desktop;
    }
  }
  
  /// 判断当前是否为桌面端
  static bool isDesktop(BuildContext context) {
    return of(context) == ScreenType.desktop;
  }
  
  /// 判断当前是否为移动端
  static bool isMobile(BuildContext context) {
    return of(context) == ScreenType.mobile;
  }
  
  /// 判断当前是否为平板端
  static bool isTablet(BuildContext context) {
    return of(context) == ScreenType.tablet;
  }
}

/// 自适应间距常量
///
/// 提供不同屏幕类型下的标准间距值，保持视觉一致性。
class AdaptiveSpacing {
  /// 超小间距（图标与文字之间）
  static double xs(BuildContext context) {
    return ResponsiveValue.select(
      context,
      mobile: 4.0,
      tablet: 4.0,
      desktop: 3.0,
    );
  }
  
  /// 小间距（表单项之间）
  static double sm(BuildContext context) {
    return ResponsiveValue.select(
      context,
      mobile: 8.0,
      tablet: 8.0,
      desktop: 6.0,
    );
  }
  
  /// 中等间距（卡片内边距）
  static double md(BuildContext context) {
    return ResponsiveValue.select(
      context,
      mobile: 16.0,
      tablet: 14.0,
      desktop: 12.0,
    );
  }
  
  /// 大间距（区块之间）
  static double lg(BuildContext context) {
    return ResponsiveValue.select(
      context,
      mobile: 24.0,
      tablet: 20.0,
      desktop: 16.0,
    );
  }
  
  /// 超大间距（页面边距）
  static double xl(BuildContext context) {
    return ResponsiveValue.select(
      context,
      mobile: 32.0,
      tablet: 28.0,
      desktop: 24.0,
    );
  }
}

/// 自适应字体大小
class AdaptiveFontSize {
  /// 小号字体（辅助文本）
  static double small(BuildContext context) {
    return ResponsiveValue.select(
      context,
      mobile: 13.0,
      tablet: 13.0,
      desktop: 12.0,
    );
  }
  
  /// 中号字体（正文）
  static double medium(BuildContext context) {
    return ResponsiveValue.select(
      context,
      mobile: 16.0,
      tablet: 15.0,
      desktop: 14.0,
    );
  }
  
  /// 大号字体（标题）
  static double large(BuildContext context) {
    return ResponsiveValue.select(
      context,
      mobile: 20.0,
      tablet: 18.0,
      desktop: 17.0,
    );
  }
  
  /// 超大号字体（页面标题）
  static double xLarge(BuildContext context) {
    return ResponsiveValue.select(
      context,
      mobile: 24.0,
      tablet: 22.0,
      desktop: 20.0,
    );
  }
}
