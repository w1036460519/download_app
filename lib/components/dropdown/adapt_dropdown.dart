import 'package:material_ui/material_ui.dart';

import '../../utils/responsive_layout.dart';
import '../common/control_size.dart';
import 'desktop_dropdown.dart';
import 'mobile_dropdown.dart';

/// 自适应平台标识
enum AdaptPlatform {
  /// 桌面端（仿 macOS 风格）
  desktop,

  /// 移动端（Material 风格）
  mobile,
}

/// 自适应下拉框代理
///
/// 根据平台自动选择桌面端（[DesktopDropdown]）或移动端（[MobileDropdown]）实现。
///
/// - [forcePlatform] 非空时强制使用指定平台
/// - [forcePlatform] 为空时从上下文判断：[ScreenType.compact] 为移动端，其余为桌面端
///
/// 桌面端参数对齐 macos_ui MacosPopupButton，移动端仅使用兼容参数。
class AdaptDropdown<T> extends StatelessWidget {
  /// 当前选中值
  final T? value;

  /// 可选项列表
  final List<T> items;

  /// 选项显示文本构建器
  final String Function(T) labelBuilder;

  /// 触发按钮显示文本构建器（默认与 [labelBuilder] 相同）
  final String Function(T)? triggerLabelBuilder;

  /// 选中变更回调
  final ValueChanged<T?>? onChanged;

  /// 控件尺寸（桌面端生效，移动端忽略）
  final ControlSize size;

  /// 未选中时占位文本
  final String? hint;

  /// 禁用态占位文本（桌面端生效）
  final String? disabledHint;

  /// 文本样式
  final TextStyle? style;

  /// 弹出菜单背景色（桌面端生效）
  final Color? popupColor;

  /// 弹出菜单最大高度（桌面端生效）
  final double? menuMaxHeight;

  /// 按钮宽度（移动端生效，桌面端使用 size 自动计算）
  final double width;

  /// 强制指定平台（为空时自动判断）
  final AdaptPlatform? forcePlatform;

  /// 亮度（显式传入以避免主题继承问题）
  final Brightness? brightness;

  const AdaptDropdown({
    super.key,
    required this.items,
    required this.labelBuilder,
    this.triggerLabelBuilder,
    this.value,
    this.onChanged,
    this.size = ControlSize.regular,
    this.hint,
    this.disabledHint,
    this.style,
    this.popupColor,
    this.menuMaxHeight,
    this.width = 120,
    this.forcePlatform,
    this.brightness,
  });

  @override
  Widget build(BuildContext context) {
    final platform = forcePlatform ?? _resolvePlatform(context);
    return switch (platform) {
      AdaptPlatform.desktop => DesktopDropdown<T>(
        items: items,
        labelBuilder: labelBuilder,
        triggerLabelBuilder: triggerLabelBuilder,
        value: value,
        onChanged: onChanged,
        size: size,
        hint: hint,
        disabledHint: disabledHint,
        style: style,
        brightness: brightness,
      ),
      AdaptPlatform.mobile => MobileDropdown<T>(
        items: items,
        labelBuilder: labelBuilder,
        value: value,
        onChanged: onChanged,
        hint: hint,
        style: style,
        width: width,
      ),
    };
  }

  static AdaptPlatform _resolvePlatform(BuildContext context) {
    // TODO: 移动端组件未适配，临时统一使用桌面端组件
    // final screenType = ScreenBreakpoints.typeOf(
    //   MediaQuery.sizeOf(context).width,
    // );
    // return screenType == ScreenType.compact
    //     ? AdaptPlatform.mobile
    //     : AdaptPlatform.desktop;
    return AdaptPlatform.desktop;
  }
}
