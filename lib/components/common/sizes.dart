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
class AppleSizes {
  AppleSizes._();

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
  // ════════════════════════════════════════════════════════════════════

  /// iOS 大标题字号（34 pt）— Large Title
  static const double iosLargeTitle = 34.0;

  /// macOS 大标题字号（26 pt）
  static const double macosLargeTitle = 26.0;

  /// iOS 标题 1 字号（28 pt）
  static const double iosTitle1 = 28.0;

  /// macOS 标题 1 字号（22 pt）
  static const double macosTitle1 = 22.0;

  /// iOS 标题 2 字号（22 pt）
  static const double iosTitle2 = 22.0;

  /// macOS 标题 2 字号（18 pt）
  static const double macosTitle2 = 18.0;

  /// iOS 标题 3 字号（20 pt）
  static const double iosTitle3 = 20.0;

  /// macOS 标题 3 字号（16 pt）
  static const double macosTitle3 = 16.0;

  /// iOS 正文字号（17 pt）— Body
  static const double iosBody = 17.0;

  /// macOS 正文字号（13 pt）— Body
  static const double macosBody = 13.0;

  /// iOS 说明文字字号（12 pt）— Caption
  static const double iosCaption = 12.0;

  /// macOS 说明文字字号（10 pt）— Caption
  static const double macosCaption = 10.0;

  /// iOS 最小可读字号（11 pt）
  static const double iosMinFont = 11.0;

  /// macOS 最小可读字号（9 pt）
  static const double macosMinFont = 9.0;
}
