import 'package:flutter/widgets.dart';

import 'adapt_glass_switch.dart';

/// 开关样式枚举
///
/// 用于指定 AdaptSwitch 使用哪种内部实现
enum SwitchStyle {
  /// 玻璃风格（基于 liquid_glass_widgets GlassSwitch）
  ///
  /// - 具有玻璃折射效果（需配合渐变/图片背景）
  /// - 震动反馈
  /// - 平台自适应尺寸
  glass,

  /// 原生风格（基于 cupertino_ui CupertinoSwitch）
  ///
  /// - 无玻璃效果
  /// - iOS 原生外观
  /// - 仅 iOS 平台有震动反馈
  // native, // 预留，后续实现
}

/// 统一开关适配器
///
/// 作为对外统一接口，内部根据 [style] 选择不同的开关实现：
/// - [SwitchStyle.glass]：使用 [AdaptGlassSwitch]（默认）
/// - 后续可扩展：native、custom 等
///
/// 使用示例：
/// ```dart
/// // 默认使用玻璃风格
/// AdaptSwitch(
///   value: isEnabled,
///   onChanged: (v) => setState(() => isEnabled = v),
/// )
///
/// // 显式指定风格
/// AdaptSwitch(
///   value: isEnabled,
///   onChanged: (v) => setState(() => isEnabled = v),
///   style: SwitchStyle.glass,
/// )
/// ```
class AdaptSwitch extends StatelessWidget {
  /// 当前开关状态
  final bool value;

  /// 状态变更回调
  final ValueChanged<bool>? onChanged;

  /// 开关样式（默认 [SwitchStyle.glass]）
  final SwitchStyle style;

  /// 是否启用震动反馈（仅 glass 风格有效，默认 true）
  final bool enableHaptics;

  /// 开关宽度（可选，覆盖自动尺寸）
  final double? width;

  /// 开关高度（可选，覆盖自动尺寸）
  final double? height;

  /// 激活状态轨道颜色（可选）
  final Color? activeColor;

  /// 未激活状态轨道颜色（可选）
  final Color? inactiveColor;

  const AdaptSwitch({
    super.key,
    required this.value,
    this.onChanged,
    this.style = SwitchStyle.glass,
    this.enableHaptics = true,
    this.width,
    this.height,
    this.activeColor,
    this.inactiveColor,
  });

  @override
  Widget build(BuildContext context) {
    return switch (style) {
      SwitchStyle.glass => AdaptGlassSwitch(
        value: value,
        onChanged: onChanged,
        enableHaptics: enableHaptics,
        width: width,
        height: height,
        activeColor: activeColor,
        inactiveColor: inactiveColor,
      ),
      // SwitchStyle.native => _buildNativeSwitch(context), // 预留
    };
  }

  // /// 原生风格开关（预留）
  // Widget _buildNativeSwitch(BuildContext context) {
  //   return CupertinoSwitch(
  //     value: value,
  //     onChanged: onChanged,
  //     activeTrackColor: activeColor,
  //   );
  // }
}
