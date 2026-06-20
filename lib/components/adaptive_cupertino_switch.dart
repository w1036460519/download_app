import 'package:flutter/cupertino.dart';
import '../utils/responsive_layout.dart';

/// 自适应 Cupertino Switch
///
/// 根据屏幕类型自动调整开关尺寸:
/// - 移动端: 标准尺寸 (符合 HIG 触摸标准)
/// - 桌面端: 缩小至 85%,更紧凑的视觉密度
///
/// 使用示例:
/// ```dart
/// AdaptiveCupertinoSwitch(
///   value: isEnabled,
///   onChanged: (value) => setState(() => isEnabled = value),
/// )
/// ```
class AdaptiveCupertinoSwitch extends StatelessWidget {
  /// 开关状态
  final bool value;
  
  /// 状态变更回调
  final ValueChanged<bool>? onChanged;
  
  /// 激活状态轨道颜色 (替代已弃用的 activeColor)
  final Color? activeTrackColor;
  
  /// 禁用状态透明度
  final double disabledOpacity;
  
  const AdaptiveCupertinoSwitch({
    required this.value,
    this.onChanged,
    this.activeTrackColor,
    this.disabledOpacity = 0.5,
    super.key,
  });
  
  @override
  Widget build(BuildContext context) {
    final isDesktop = ResponsiveValue.isDesktop(context);
    
    // 桌面端缩小 Switch 尺寸
    if (isDesktop) {
      return Transform.scale(
        scale: 0.85,  // 缩小 15%
        child: CupertinoSwitch(
          value: value,
          onChanged: onChanged,
          activeTrackColor: activeTrackColor,
        ),
      );
    }
    
    // 移动端保持标准尺寸
    return CupertinoSwitch(
      value: value,
      onChanged: onChanged,
      activeTrackColor: activeTrackColor,
    );
  }
}
