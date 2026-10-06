import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../utils/responsive_layout.dart';
import '../common/control_size.dart';
import '../dropdown/adapt_dropdown.dart' show AdaptPlatform;
import 'desktop_switch.dart';
import 'mobile_switch.dart';

/// 自适应开关代理
///
/// 根据平台自动选择桌面端（[DesktopSwitch]）或移动端（[MobileSwitch]）实现。
///
/// - [forcePlatform] 非空时强制使用指定平台
/// - [forcePlatform] 为空时从上下文判断：[ScreenType.compact] 为移动端，其余为桌面端
///
/// 桌面端参数对齐 macos_ui MacosSwitch，移动端仅使用 value / onChanged / semanticLabel。
class AdaptSwitch extends StatelessWidget {
  /// 当前开关状态
  final bool value;

  /// 控件尺寸（桌面端生效，默认 [ControlSize.regular]）
  final ControlSize size;

  /// 状态变更回调
  final ValueChanged<bool>? onChanged;

  /// 拖拽起始行为（桌面端生效）
  final DragStartBehavior dragStartBehavior;

  /// 开启态轨道颜色（桌面端默认 primary，移动端由 Material Switch 自行处理）
  final Color? activeColor;

  /// 关闭态轨道颜色（桌面端生效）
  final Color? trackColor;

  /// 滑块颜色（桌面端生效）
  final Color? knobColor;

  /// 语义标签
  final String? semanticLabel;

  /// 强制指定平台（为空时自动判断）
  final AdaptPlatform? forcePlatform;

  const AdaptSwitch({
    super.key,
    required this.value,
    this.size = ControlSize.regular,
    this.onChanged,
    this.dragStartBehavior = DragStartBehavior.start,
    this.activeColor,
    this.trackColor,
    this.knobColor,
    this.semanticLabel,
    this.forcePlatform,
  });

  @override
  Widget build(BuildContext context) {
    final platform = forcePlatform ?? _resolvePlatform(context);
    return switch (platform) {
      AdaptPlatform.desktop => DesktopSwitch(
        value: value,
        size: size,
        onChanged: onChanged,
        dragStartBehavior: dragStartBehavior,
        activeColor: activeColor,
        trackColor: trackColor,
        knobColor: knobColor,
        semanticLabel: semanticLabel,
      ),
      AdaptPlatform.mobile => MobileSwitch(
        value: value,
        onChanged: onChanged,
        semanticLabel: semanticLabel,
      ),
    };
  }

  static AdaptPlatform _resolvePlatform(BuildContext context) {
    final screenType = ScreenBreakpoints.typeOf(
      MediaQuery.sizeOf(context).width,
    );
    return screenType == ScreenType.compact
        ? AdaptPlatform.mobile
        : AdaptPlatform.desktop;
  }
}
