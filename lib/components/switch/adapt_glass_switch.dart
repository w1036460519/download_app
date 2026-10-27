import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/common/colors.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// 玻璃开关组件（基于 liquid_glass_widgets GlassSwitch）
///
/// 根据 Apple HIG 规范，针对不同平台自适应尺寸：
/// - **Mobile (compact)**: iOS 标准尺寸 51×31 pt
/// - **Tablet (medium)**: iOS 标准尺寸 51×31 pt（iPad 与 iOS 相同）
/// - **Desktop (expanded)**: macOS 标准尺寸 40×24 pt（稍小以适配桌面密度）
///
/// 特性：
/// - 玻璃折射效果（需配合渐变/图片背景）
/// - 震动反馈（默认开启，可通过 enableHaptics 禁用）
/// - 独立玻璃层（useOwnLayer: true），避免被父容器 avoidsRefraction 影响
/// - 激活状态颜色跟随主题色（CupertinoTheme.primaryColor）
///
/// 使用建议：
/// - 在 GlassGroupedSection/GlassContainer.card 内使用时，保持 useOwnLayer: true
/// - 在纯色背景下玻璃效果不可见，需配合渐变背景
/// - 如需无玻璃效果的开关，请使用 AdaptSwitch（基于 CupertinoSwitch）
class AdaptGlassSwitch extends StatelessWidget {
  /// 当前开关状态
  final bool value;

  /// 状态变更回调
  final ValueChanged<bool>? onChanged;

  /// 是否启用震动反馈（默认 true）
  final bool enableHaptics;

  /// 开关宽度（默认根据平台自动设置）
  final double? width;

  /// 开关高度（默认根据平台自动设置）
  final double? height;

  /// 激活状态轨道颜色（默认跟随主题色）
  final Color? activeColor;

  /// 未激活状态轨道颜色
  final Color? inactiveColor;

  const AdaptGlassSwitch({
    super.key,
    required this.value,
    this.onChanged,
    this.enableHaptics = true,
    this.width,
    this.height,
    this.activeColor,
    this.inactiveColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = CupertinoTheme.of(context);
    Brightness brightness = CupertinoTheme.of(context).brightness ?? Brightness.light;

    // 默认使用主题色作为激活状态颜色
    final effectiveActiveColor = activeColor ?? theme.primaryColor;

    return GlassSwitch(
      value: value,
      onChanged: onChanged ?? (_) {},
      useOwnLayer: true,
      // 独立玻璃层，避免被父容器禁用折射
      enableHaptics: enableHaptics,
      activeColor: effectiveActiveColor,
      inactiveColor: inactiveColor ?? AppColors.unActive(brightness),
    );
  }
}
