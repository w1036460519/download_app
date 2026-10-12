import 'package:cupertino_ui/cupertino_ui.dart';

/// Apple 系统颜色定义（来源：Apple HIG + Flutter CupertinoColors）
///
/// 所有颜色均来自 Apple 官方语义化颜色 [CupertinoColors]，
/// iOS 与 macOS 共用同一套色值（`UIColor` / `NSColor` 语义一致）。
/// 通过 [Brightness] 返回对应的 Material [Color]，桌面端与移动端通用。
///
/// 颜色映射参考：
/// - https://developer.apple.com/design/human-interface-guidelines/color
/// - https://developer.apple.com/documentation/uikit/uicolor
///
/// 使用方式：
/// ```dart
/// final brightness = Theme.of(context).brightness;
/// final highlightColor = AppleColors.highlight(brightness);
/// ```
class AppleColors {
  AppleColors._();

  // ── Accent Colors ──

  /// 系统强调色 - 浅色模式
  /// 对应 Apple HIG: `blue` Light
  static const Color accentLight = Color(0xFF0088FF);

  /// 系统强调色 - 深色模式
  /// 对应 Apple HIG: `blue` Dark
  static const Color accentDark = Color(0xFF0091FF);

  // ── Accent / Highlight ──

  /// 系统强调色（用于选中、悬停、聚焦高亮）
  /// 对应 Apple HIG: `blue`
  /// - Light: #0088FF (ARGB: 255, 0, 136, 255)
  /// - Dark:  #0091FF (ARGB: 255, 0, 145, 255)
  static Color highlight(Brightness brightness) =>
      brightness == Brightness.dark ? accentDark : accentLight;

  // ── Background ──

  /// 弹出菜单背景色（用于 popover、dropdown menu 等浮层）
  /// 对应 Apple: `secondarySystemBackground` / `UIColor.secondarySystemBackground`
  /// - Light: #F2F2F7 (ARGB: 255, 242, 242, 247)
  /// - Dark:  #1C1C1E (ARGB: 255, 28, 28, 30)
  static Color popupBackground(Brightness brightness) =>
      _resolve(CupertinoColors.secondarySystemBackground, brightness);

  /// 控件背景色（用于 button、textfield 等控件表面）
  /// 对应 Apple: `systemBackground` / `UIColor.systemBackground`
  /// - Light: #FFFFFF
  /// - Dark:  #000000
  static Color controlBackground(Brightness brightness) =>
      _resolve(CupertinoColors.systemBackground, brightness);

  /// 分组列表背景色（用于 Settings 等分组页面的整体背景）
  /// 对应 Apple: `systemGroupedBackground` / `UIColor.systemGroupedBackground`
  /// - Light: #F2F2F7 (ARGB: 255, 242, 242, 247)
  /// - Dark:  #191A1C (ARGB: 255, 25, 26, 28)
  static Color groupedBackground(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xFF191A1C)
      : const Color(0xFFF2F2F7);

  /// 分组卡片背景色（用于 Settings 中每个分组卡片的背景）
  /// 对应 Apple: `secondarySystemGroupedBackground` / `UIColor.secondarySystemGroupedBackground`
  /// - Light: #FFFFFF (ARGB: 255, 255, 255, 255)
  /// - Dark:  #1C1C1E (ARGB: 255, 28, 28, 30)
  static Color secondarySystemGroupedBackground(Brightness brightness) =>
      _resolve(CupertinoColors.secondarySystemGroupedBackground, brightness);

  static Color tertiarySystemGroupedBackground(Brightness brightness) =>
      _resolve(CupertinoColors.tertiarySystemGroupedBackground, brightness);

  /// 背景色（页面整体背景）
  /// 对应 Apple: `systemGroupedBackground`
  /// - Light: #F2F2F7 (ARGB: 255, 242, 242, 247)
  /// - Dark:  #1C1C1E (ARGB: 255, 28, 28, 30)
  static Color background(Brightness brightness) =>
      _resolve(CupertinoColors.systemBackground, brightness);

  /// 二级背景色（卡片背景）
  /// 对应 Apple: `secondarySystemGroupedBackground`
  /// - Light: #FFFFFF (ARGB: 255, 255, 255, 255)
  /// - Dark:  #2C2C2E (ARGB: 255, 44, 44, 46)
  static Color secondaryBackground(Brightness brightness) =>
      _resolve(CupertinoColors.secondarySystemBackground, brightness);

  static Color tertiarySystemBackground(Brightness brightness) =>
      _resolve(CupertinoColors.tertiarySystemBackground, brightness);

  /// 控件悬停/激活背景色
  /// - Light: #E4E4E4 (ARGB: 255, 228, 228, 228)
  /// - Dark:  #394246 (ARGB: 255, 57, 66, 70)
  static Color hoverBackground(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xFF394246)
      : const Color(0xFFE4E4E4);

  // ── Gray Scale ──

  /// Gray 1（基础灰色）
  /// 对应 Apple: `systemGray` / `UIColor.systemGray`
  /// - Light: #8E8E93 (ARGB: 255, 142, 142, 147)
  /// - Dark:  #8E8E93 (ARGB: 255, 142, 142, 147)
  static Color gray1(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0xFF8E8E93)
      : const Color(0xFF8E8E93);

  /// Gray 2（二级灰色）
  /// 对应 Apple: `systemGray2` / `UIColor.systemGray2`
  /// - Light: #AEAEB2 (ARGB: 255, 174, 174, 178)
  /// - Dark:  #636366 (ARGB: 255, 99, 99, 102)
  static Color gray2(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0xFF636366)
      : const Color(0xFFAEAEB2);

  /// Gray 3（三级灰色）
  /// 对应 Apple: `systemGray3` / `UIColor.systemGray3`
  /// - Light: #C7C7CC (ARGB: 255, 199, 199, 204)
  /// - Dark:  #48484A (ARGB: 255, 72, 72, 74)
  static Color gray3(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0xFF48484A)
      : const Color(0xFFC7C7CC);

  /// Gray 5（五级灰色）
  /// 对应 Apple: `systemGray5` / `UIColor.systemGray5`
  /// - Light: #E5E5EA (ARGB: 255, 229, 229, 234)
  /// - Dark:  #2C2C2E (ARGB: 255, 44, 44, 46)
  static Color gray5(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0xFF2C2C2E)
      : const Color(0xFFE5E5EA);

  /// Gray 6（六级灰色，最浅/最深）
  /// 对应 Apple: `systemGray6` / `UIColor.systemGray6`
  /// - Light: #F2F2F7 (ARGB: 255, 242, 242, 247)
  /// - Dark:  #1C1C1E (ARGB: 255, 28, 28, 30)
  static Color gray6(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0xFF1C1C1E)
      : const Color(0xFFF2F2F7);

  // ── Text ──

  /// 主要文字颜色
  /// 对应 Apple: `label` / `UIColor.label`
  /// macOS 实际渲染值（非纯黑/纯白，P3 色域适配）
  /// - Light: #1D1D1F (ARGB: 255, 29, 29, 31)
  /// - Dark:  #F5F5F7 (ARGB: 255, 245, 245, 247)
  static Color label(Brightness brightness) =>
      _resolve(CupertinoColors.label, brightness);

  /// 次要文字颜色（用于辅助说明）
  /// 对应 Apple: `secondaryLabel` / `UIColor.secondaryLabel`
  /// - Light: RGBA(60, 60, 67, 0.60)
  /// - Dark:  RGBA(235, 235, 245, 0.60)
  static Color secondaryLabel(Brightness brightness) =>
      _resolve(CupertinoColors.secondaryLabel, brightness);

  /// 三级文字颜色（用于更次要的说明文字）
  /// 对应 Apple: `tertiaryLabel` / `UIColor.tertiaryLabel`
  /// - Light: RGBA(60, 60, 67, 0.30)
  /// - Dark:  RGBA(235, 235, 245, 0.30)
  static Color tertiaryLabel(Brightness brightness) =>
      _resolve(CupertinoColors.tertiaryLabel, brightness);

  /// 四级文字颜色（用于最弱的提示文字）
  /// 对应 Apple: `quaternaryLabel` / `UIColor.quaternaryLabel`
  /// - Light: RGBA(60, 60, 67, 0.18)
  /// - Dark:  RGBA(235, 235, 245, 0.18)
  static Color quaternaryLabel(Brightness brightness) =>
      _resolve(CupertinoColors.quaternaryLabel, brightness);

  /// 占位符文字颜色（用于输入框 hint）
  /// 对应 Apple: `placeholderText` / `UIColor.placeholderText`
  /// - Light: RGBA(60, 60, 67, 0.30)
  /// - Dark:  RGBA(235, 235, 245, 0.30)
  static Color placeholderText(Brightness brightness) =>
      _resolve(CupertinoColors.placeholderText, brightness);

  // ── Border / Separator ──

  /// 不透明分隔线/边框色（用于控件边框）
  /// 对应 Apple: `opaqueSeparator` / `UIColor.opaqueSeparator`
  /// - Light: #C6C6C8 (ARGB: 255, 198, 198, 200)
  /// - Dark:  #38383A (ARGB: 255, 56, 56, 58)
  static Color border(Brightness brightness) =>
      _resolve(CupertinoColors.opaqueSeparator, brightness);

  /// 半透明分隔线色（用于列表分隔线等允许透底的场景）
  /// 对应 Apple: `separator` / `UIColor.separator`
  /// - Light: RGBA(60, 60, 67, 0.29)
  /// - Dark:  RGBA(84, 84, 88, 0.60)
  static Color separator(Brightness brightness) =>
      _resolve(CupertinoColors.separator, brightness);

  // ── Fill / Disabled ──

  /// 系统填充色（用于 disabled 控件背景）
  /// 对应 Apple: `systemFill` / `UIColor.systemFill`
  /// - Light: RGBA(120, 120, 128, 0.20)
  /// - Dark:  RGBA(120, 120, 128, 0.36)
  static Color systemFill(Brightness brightness) =>
      _resolve(CupertinoColors.systemFill, brightness);

  /// 二级系统填充色（用于 disabled 控件的次级背景）
  /// 对应 Apple: `secondarySystemFill` / `UIColor.secondarySystemFill`
  /// - Light: RGBA(120, 120, 128, 0.16)
  /// - Dark:  RGBA(120, 120, 128, 0.32)
  static Color secondarySystemFill(Brightness brightness) =>
      _resolve(CupertinoColors.secondarySystemFill, brightness);

  /// 下拉框控件背景色（用于 dropdown trigger 等控件表面）
  /// 对应 macOS 原生控件背景色
  /// - Light: #E4E4E4 (ARGB: 255, 228, 228, 228)
  /// - Dark:  #394246 (ARGB: 255, 57, 66, 70)
  static Color dropdownBackground(Brightness brightness) =>
      brightness == Brightness.dark
      ? const Color(0xFF394246)
      : const Color(0xFFE4E4E4);

  // ── Link ──

  /// 链接颜色
  /// 对应 Apple: `link` / `UIColor.link`
  /// - Light: #007AFF
  /// - Dark:  #0984FF
  static Color link(Brightness brightness) =>
      _resolve(CupertinoColors.link, brightness);

  // ── System Colors（Apple 12 色板）──

  /// 系统红色
  /// 对应 Apple: `systemRed` / `UIColor.systemRed`
  /// - Light: #FF3B30 / Dark: #FF453A
  static Color systemRed(Brightness brightness) =>
      _resolve(CupertinoColors.systemRed, brightness);

  /// 系统橙色
  /// 对应 Apple: `systemOrange` / `UIColor.systemOrange`
  /// - Light: #FF9500 / Dark: #FF9F0A
  static Color systemOrange(Brightness brightness) =>
      _resolve(CupertinoColors.systemOrange, brightness);

  /// 系统黄色
  /// 对应 Apple: `systemYellow` / `UIColor.systemYellow`
  /// - Light: #FFCC00 / Dark: #FFD60A
  static Color systemYellow(Brightness brightness) =>
      _resolve(CupertinoColors.systemYellow, brightness);

  /// 系统绿色
  /// 对应 Apple: `systemGreen` / `UIColor.systemGreen`
  /// - Light: #34C759 / Dark: #30D158
  static Color systemGreen(Brightness brightness) =>
      _resolve(CupertinoColors.systemGreen, brightness);

  /// 系统薄荷色
  /// 对应 Apple: `systemMint` / `UIColor.systemMint`
  /// - Light: #00C7BE / Dark: #63E6E2
  static Color systemMint(Brightness brightness) =>
      _resolve(CupertinoColors.systemMint, brightness);

  /// 系统青绿色
  /// 对应 Apple: `systemTeal` / `UIColor.systemTeal`
  /// - Light: #5AC8FA / Dark: #64D2FF
  static Color systemTeal(Brightness brightness) =>
      _resolve(CupertinoColors.systemTeal, brightness);

  /// 系统青色
  /// 对应 Apple: `systemCyan` / `UIColor.systemCyan`
  /// - Light: #32ADE6 / Dark: #64D2FF
  static Color systemCyan(Brightness brightness) =>
      _resolve(CupertinoColors.systemCyan, brightness);

  /// 系统蓝色
  /// 对应 Apple: `systemBlue` / `UIColor.systemBlue`
  /// - Light: #007AFF / Dark: #0A84FF
  static Color blue(Brightness brightness) =>
      _resolve(CupertinoColors.systemBlue, brightness);

  /// 系统靛蓝色
  /// 对应 Apple: `systemIndigo` / `UIColor.systemIndigo`
  /// - Light: #5856D6 / Dark: #5E5CE6
  static Color systemIndigo(Brightness brightness) =>
      _resolve(CupertinoColors.systemIndigo, brightness);

  /// 系统紫色
  /// 对应 Apple: `systemPurple` / `UIColor.systemPurple`
  /// - Light: #AF52DE / Dark: #BF5AF2
  static Color systemPurple(Brightness brightness) =>
      _resolve(CupertinoColors.systemPurple, brightness);

  /// 系统粉色
  /// 对应 Apple: `systemPink` / `UIColor.systemPink`
  /// - Light: #FF2D55 / Dark: #FF375F
  static Color systemPink(Brightness brightness) =>
      _resolve(CupertinoColors.systemPink, brightness);

  /// 系统棕色
  /// 对应 Apple: `systemBrown` / `UIColor.systemBrown`
  /// - Light: #A2845E / Dark: #AC8E68
  static Color systemBrown(Brightness brightness) =>
      _resolve(CupertinoColors.systemBrown, brightness);

  /// 将 [CupertinoDynamicColor] 根据亮度解析为 [Color]
  ///
  /// 直接选取 [CupertinoDynamicColor] 中对应亮度的颜色值，
  /// 确保与 Apple 官方 `UIColor`/`NSColor` 定义一致。
  static Color _resolve(CupertinoDynamicColor color, Brightness brightness) {
    return brightness == Brightness.dark ? color.darkColor : color.color;
  }
}
