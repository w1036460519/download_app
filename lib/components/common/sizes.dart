import 'dart:io';

import '../../utils/responsive_layout.dart';
import 'control_size.dart';

/// Apple 系统尺寸令牌（来源：Apple HIG）
///
/// Apple 不直接定义组件维度，而是定义抽象的尺寸令牌（mini/small/regular/large），
/// 各组件按令牌映射到具体尺寸。本类统一提供这些基础令牌，供所有组件引用。
///
/// 尺寸单位 pt 与 Flutter logical pixel 在 iOS/macOS 上 1:1 等价。
///
/// 参考：
/// - https://developer.apple.com/design/human-interface-guidelines/accessibility
/// - https://developer.apple.com/design/human-interface-guidelines/typography
/// - https://developer.apple.com/design/human-interface-guidelines/layout
class AppSizes {
  AppSizes._();

  // ════════════════════════════════════════════════════════════════════
  // 尺寸令牌（Size Tokens）
  //
  // Apple HIG 只定义两种控件尺寸（来源：Apple HIG Accessibility）：
  // - Default（默认）：28×28 pt
  // - Minimum（最小）：20×20 pt
  // ════════════════════════════════════════════════════════════════════

  /// 最小令牌高度（20 pt）
  /// 来源：Apple HIG — Minimum control size
  static const double tokenMinimum = 20.0;

  /// 默认令牌高度（28 pt）
  /// 来源：Apple HIG — Default control size
  static const double tokenDefault = 28.0;

  /// 根据 [ControlSize] 获取对应的令牌高度
  static double tokenHeight(ControlSize size) => switch (size) {
    ControlSize.minimum => tokenMinimum,
    ControlSize.regular || ControlSize.defaultSize => tokenDefault,
  };

  // ════════════════════════════════════════════════════════════════════
  // 交互区域（Touch / Click Targets）
  //
  // 来源：Apple HIG Accessibility — "Default control size / Minimum control size"
  // ════════════════════════════════════════════════════════════════════

  /// iOS 默认触摸区域（44×44 pt）
  static const double iosDefaultTapTarget = 44.0;

  /// iOS 最小触摸区域（28×28 pt）
  static const double iosMinTapTarget = 28.0;

  /// macOS 默认点击区域（28×28 pt）
  static const double macosDefaultClickTarget = 28.0;

  /// macOS 最小点击区域（20×20 pt）
  static const double macosMinClickTarget = 20.0;

  // ════════════════════════════════════════════════════════════════════
  // 圆角（Border Radius）
  //
  // 来源：Apple HIG 大圆角风格 + macos_ui 源码
  // ════════════════════════════════════════════════════════════════════

  /// iOS 控件圆角（8 pt）
  static const double iosControlRadius = 8.0;

  /// iOS 卡片圆角（12 pt）
  static const double iosCardRadius = 12.0;

  /// macOS 控件圆角（8 pt）
  /// 来源：Apple Liquid Glass 设计语言（macOS 26+ / iOS 26+）
  /// Apple 新设计语言采用更圆润的形状以优雅嵌入窗口角落
  static const double macosControlRadius = 8.0;

  /// macOS 卡片圆角（12 pt）
  /// 来源：Apple Liquid Glass 设计语言（macOS 26+ / iOS 26+）
  static const double macosCardRadius = 12.0;

  // ════════════════════════════════════════════════════════════════════
  // 间距（Spacing）
  //
  // 来源：Apple HIG Layout
  // ════════════════════════════════════════════════════════════════════

  /// 控件间间距（8 pt）
  static const double controlSpacing = 8.0;

  /// iOS 分组间距（20 pt）
  static const double iosGroupSpacing = 20.0;

  /// macOS 分组间距（16 pt）
  static const double macosGroupSpacing = 16.0;

  /// iOS 页边距（16 pt）
  static const double iosPageMargin = 16.0;

  /// macOS 页边距（20 pt）
  static const double macosPageMargin = 20.0;

  /// 分割线厚度（0.5 pt）
  static const double dividerThickness = 0.5;

  // ════════════════════════════════════════════════════════════════════
  // 字体大小（Typography）
  //
  // 来源：Apple HIG Typography — SF Pro 字体规范
  // https://developer.apple.com/design/human-interface-guidelines/typography
  //
  // 命名对齐 Apple 文本样式：largeTitle / title1-3 / headline / body /
  // callout / subheadline / footnote / caption1-2
  // desktop 端使用 macOS 字号，mobile 端使用 iOS 字号（大号默认档）
  // ════════════════════════════════════════════════════════════════════

  /// 大标题字号 — Large Title
  /// iOS 34pt / macOS 26pt
  static const double mobileLargeTitle = 34.0;
  static const double desktopLargeTitle = 26.0;

  /// 标题 1 字号 — Title 1
  /// iOS 28pt / macOS 22pt
  static const double mobileTitle1 = 28.0;
  static const double desktopTitle1 = 22.0;

  /// 标题 2 字号 — Title 2
  /// iOS 22pt / macOS 17pt
  static const double mobileTitle2 = 22.0;
  static const double desktopTitle2 = 17.0;

  /// 标题 3 字号 — Title 3
  /// iOS 20pt / macOS 15pt
  static const double mobileTitle3 = 20.0;
  static const double desktopTitle3 = 15.0;

  /// 提要字号 — Headline
  /// iOS 17pt / macOS 13pt
  static const double mobileHeadline = 17.0;
  static const double desktopHeadline = 13.0;

  /// 正文字号 — Body
  /// iOS 17pt / macOS 13pt
  static const double mobileBody = 17.0;
  static const double desktopBody = 13.0;

  /// 标注字号 — Callout
  /// iOS 16pt / macOS 12pt
  static const double mobileCallout = 16.0;
  static const double desktopCallout = 12.0;

  /// 副标题字号 — Subheadline
  /// iOS 15pt / macOS 11pt
  static const double mobileSubheadline = 15.0;
  static const double desktopSubheadline = 11.0;

  /// 脚注字号 — Footnote
  /// iOS 13pt / macOS 10pt
  static const double mobileFootnote = 13.0;
  static const double desktopFootnote = 10.0;

  /// 说明 1 字号 — Caption 1
  /// iOS 12pt / macOS 10pt
  static const double mobileCaption1 = 12.0;
  static const double desktopCaption1 = 10.0;

  /// 说明 2 字号 — Caption 2
  /// iOS 11pt / macOS 10pt
  static const double mobileCaption2 = 11.0;
  static const double desktopCaption2 = 10.0;

  // ════════════════════════════════════════════════════════════════════
  // 平台自适应字体大小（Typography - Platform Adaptive）
  //
  // expanded 模式使用 macOS 字号，compact / medium 模式使用 iOS 字号
  // ════════════════════════════════════════════════════════════════════

  /// 大标题 — Large Title（iOS 34pt / macOS 26pt）
  static double largeTitle(ScreenType screenType) =>
      screenType == ScreenType.expanded ? desktopLargeTitle : mobileLargeTitle;

  /// 标题 1 — Title 1（iOS 28pt / macOS 22pt）
  static double title1(ScreenType screenType) => screenType == ScreenType.expanded ? desktopTitle1 : mobileTitle1;

  /// 标题 2 — Title 2（iOS 22pt / macOS 17pt）
  static double title2(ScreenType screenType) => screenType == ScreenType.expanded ? desktopTitle2 : mobileTitle2;

  /// 标题 3 — Title 3（iOS 20pt / macOS 15pt）
  static double title3(ScreenType screenType) => screenType == ScreenType.expanded ? desktopTitle3 : mobileTitle3;

  /// 提要 — Headline（iOS 17pt / macOS 13pt）
  static double headline(ScreenType screenType) => screenType == ScreenType.expanded ? desktopHeadline : mobileHeadline;

  /// 正文 — Body（iOS 17pt / macOS 13pt）
  static double body(ScreenType screenType) => screenType == ScreenType.expanded ? desktopBody : mobileBody;

  /// 标注 — Callout（iOS 16pt / macOS 12pt）
  static double callout(ScreenType screenType) => screenType == ScreenType.expanded ? desktopCallout : mobileCallout;

  /// 副标题 — Subheadline（iOS 15pt / macOS 11pt）
  static double subheadline(ScreenType screenType) =>
      screenType == ScreenType.expanded ? desktopSubheadline : mobileSubheadline;

  /// 脚注 — Footnote（iOS 13pt / macOS 10pt）
  static double footnote(ScreenType screenType) => screenType == ScreenType.expanded ? desktopFootnote : mobileFootnote;

  /// 说明 1 — Caption 1（iOS 12pt / macOS 10pt）
  static double caption1(ScreenType screenType) => screenType == ScreenType.expanded ? desktopCaption1 : mobileCaption1;

  /// 说明 2 — Caption 2（iOS 11pt / macOS 10pt）
  static double caption2(ScreenType screenType) => screenType == ScreenType.expanded ? desktopCaption2 : mobileCaption2;

  /// 是否为移动端
  /// 移动端平台为 iOS / Android
  /// 返回 true 表示当前平台为移动端，false 表示当前平台为桌面端
  static bool isMobile() {
    return Platform.isIOS || Platform.isAndroid;
  }

  /// 是否为桌面端
  /// 桌面端平台为 macOS / Linux / Windows
  /// 返回 true 表示当前平台为桌面端，false 表示当前平台为移动端
  static bool isDesktop() {
    return Platform.isMacOS || Platform.isLinux || Platform.isWindows;
  }

  /// 获取屏幕缩放比例
  /// 移动端返回 1.0，桌面端返回 0.85
  static double getScale() {
    return isMobile() ? 1.0 : 0.85;
  }
}
