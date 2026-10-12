import 'package:flutter/material.dart';

import '../../utils/responsive_layout.dart';
import 'colors.dart';
import 'sizes.dart';

/// Apple 文本样式定义（来源：Apple HIG Typography）
///
/// 封装字号 + 字重 + 颜色为完整 [TextStyle]，调用方无需分别指定。
/// 字重按 Apple HIG 规范定义：常规样式取「粗细」列，expanded 模式取「强调粗细」列。
///
/// 字号来源：[AppleSizes]（iOS / macOS 双端）
/// 颜色来源：[AppleColors]（label / secondaryLabel / placeholderText）
/// 字重来源：Apple HIG 文本样式表「粗细」与「强调粗细」列
///
/// 参考：
/// - https://developer.apple.com/design/human-interface-guidelines/typography
///
/// 使用方式：
/// ```dart
/// Text('标题', style: AppleTextStyles.title1(brightness, screenType))
/// ```
class AppleTextStyles {
  AppleTextStyles._();

  /// 是否为 expanded 模式（使用 macOS 规格，取「强调粗细」列）
  static bool _isExpanded(ScreenType screenType) =>
      screenType == ScreenType.expanded;

  // ── 标题类（一级信息，使用 label 颜色）──

  /// 大标题样式 — Large Title
  /// iOS 34pt / macOS 26pt，常规体，强调粗体
  static TextStyle largeTitle(Brightness brightness, ScreenType screenType) =>
      TextStyle(
        fontSize: AppleSizes.largeTitle(screenType),
        color: AppleColors.label(brightness),
        fontWeight: _isExpanded(screenType) ? FontWeight.w700 : FontWeight.w400,
      );

  /// 标题 1 样式 — Title 1
  /// iOS 28pt / macOS 22pt，常规体，强调粗体
  static TextStyle title1(Brightness brightness, ScreenType screenType) =>
      TextStyle(
        fontSize: AppleSizes.title1(screenType),
        color: AppleColors.label(brightness),
        fontWeight: _isExpanded(screenType) ? FontWeight.w700 : FontWeight.w400,
      );

  /// 标题 2 样式 — Title 2
  /// iOS 22pt / macOS 17pt，常规体，强调粗体
  static TextStyle title2(Brightness brightness, ScreenType screenType) =>
      TextStyle(
        fontSize: AppleSizes.title2(screenType),
        color: AppleColors.label(brightness),
        fontWeight: _isExpanded(screenType) ? FontWeight.w700 : FontWeight.w400,
      );

  /// 标题 3 样式 — Title 3
  /// iOS 20pt / macOS 15pt，常规体，强调中粗体
  static TextStyle title3(Brightness brightness, ScreenType screenType) =>
      TextStyle(
        fontSize: AppleSizes.title3(screenType),
        color: AppleColors.label(brightness),
        fontWeight: _isExpanded(screenType) ? FontWeight.w600 : FontWeight.w400,
      );

  // ── 正文类（常规信息，使用 label 颜色）──

  /// 提要样式 — Headline
  /// iOS 17pt 中粗体 / macOS 13pt 粗体，强调特黑体
  static TextStyle headline(Brightness brightness, ScreenType screenType) =>
      TextStyle(
        fontSize: AppleSizes.headline(screenType),
        color: AppleColors.label(brightness),
        fontWeight: _isExpanded(screenType) ? FontWeight.w800 : FontWeight.w500,
      );

  /// 正文样式 — Body
  /// iOS 17pt / macOS 13pt，常规体，强调中粗体
  static TextStyle body(Brightness brightness, ScreenType screenType) =>
      TextStyle(
        fontSize: AppleSizes.body(screenType),
        color: AppleColors.label(brightness),
        fontWeight: _isExpanded(screenType) ? FontWeight.w500 : FontWeight.w400,
      );

  /// 标注样式 — Callout
  /// iOS 16pt / macOS 12pt，常规体，强调中粗体
  static TextStyle callout(Brightness brightness, ScreenType screenType) =>
      TextStyle(
        fontSize: AppleSizes.callout(screenType),
        color: AppleColors.label(brightness),
        fontWeight: _isExpanded(screenType) ? FontWeight.w500 : FontWeight.w400,
      );

  // ── 辅助类（次要信息，使用 secondaryLabel 颜色）──

  /// 副标题样式 — Subheadline
  /// iOS 15pt / macOS 11pt，常规体，强调中粗体
  /// 用于次要说明文字，颜色降级为 secondaryLabel
  static TextStyle subheadline(Brightness brightness, ScreenType screenType) =>
      TextStyle(
        fontSize: AppleSizes.subheadline(screenType),
        color: AppleColors.secondaryLabel(brightness),
        fontWeight: _isExpanded(screenType) ? FontWeight.w500 : FontWeight.w400,
      );

  /// 脚注样式 — Footnote
  /// iOS 13pt / macOS 10pt，常规体，强调中粗体
  static TextStyle footnote(Brightness brightness, ScreenType screenType) =>
      TextStyle(
        fontSize: AppleSizes.footnote(screenType),
        color: AppleColors.secondaryLabel(brightness),
        fontWeight: _isExpanded(screenType) ? FontWeight.w500 : FontWeight.w400,
      );

  /// 说明 1 样式 — Caption 1
  /// iOS 12pt / macOS 10pt，常规体，强调中号/中粗体
  static TextStyle caption1(Brightness brightness, ScreenType screenType) =>
      TextStyle(
        fontSize: AppleSizes.caption1(screenType),
        color: AppleColors.secondaryLabel(brightness),
        fontWeight: _isExpanded(screenType) ? FontWeight.w500 : FontWeight.w400,
      );

  /// 说明 2 样式 — Caption 2
  /// iOS 11pt 常规体 / macOS 10pt 中号，强调中粗体
  static TextStyle caption2(Brightness brightness, ScreenType screenType) =>
      TextStyle(
        fontSize: AppleSizes.caption2(screenType),
        color: AppleColors.secondaryLabel(brightness),
        fontWeight: _isExpanded(screenType) ? FontWeight.w500 : FontWeight.w500,
      );

  // ── 占位符样式 ──

  /// 占位符文字样式 — Placeholder
  /// 使用 placeholderText 颜色，字号同 body，常规体
  static TextStyle placeholder(Brightness brightness, ScreenType screenType) =>
      TextStyle(
        fontSize: AppleSizes.body(screenType),
        color: AppleColors.placeholderText(brightness),
        fontWeight: FontWeight.w400,
      );
}
