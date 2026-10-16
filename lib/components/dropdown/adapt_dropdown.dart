import 'package:cupertino_ui/cupertino_ui.dart';

import '../common/control_size.dart';
import 'cupertino_dropdown.dart';

/// 自适应平台标识
enum AdaptPlatform {
  /// Cupertino 风格（cupertino_ui MenuAnchor，全平台默认）
  cupertino,

  /// 桌面端（Material MenuAnchor，保留兼容）
  desktop,

  /// 移动端（Material 风格，保留兼容）
  mobile,
}

/// 自适应下拉框代理
///
/// 默认使用 Cupertino 风格（[CupertinoDropdown]），
/// 可通过 [forcePlatform] 切换为桌面端（[DesktopDropdown]）或移动端（[MobileDropdown]）。
///
/// - [forcePlatform] 非空时强制使用指定平台
/// - [forcePlatform] 为空时默认 [AdaptPlatform.cupertino]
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

  /// 控件尺寸（desktop 模式生效，其余忽略）
  final ControlSize size;

  /// 未选中时占位文本
  final String? hint;

  /// 禁用态占位文本（desktop 模式生效）
  final String? disabledHint;

  /// 文本样式
  final TextStyle? style;

  /// 弹出菜单背景色（desktop 模式生效）
  final Color? popupColor;

  /// 弹出菜单最大高度（desktop 模式生效）
  final double? menuMaxHeight;

  /// 按钮宽度（mobile 模式生效）
  final double width;

  /// 强制指定平台（为空时默认 cupertino）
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
    final platform = forcePlatform ?? AdaptPlatform.cupertino;
    return switch (platform) {
      AdaptPlatform.cupertino => CupertinoDropdown<T>(
        items: items,
        labelBuilder: labelBuilder,
        triggerLabelBuilder: triggerLabelBuilder,
        value: value,
        onChanged: onChanged,
      ),
      // TODO: Handle this case.
      AdaptPlatform.desktop => throw UnimplementedError(),
      // TODO: Handle this case.
      AdaptPlatform.mobile => throw UnimplementedError(),
    };
  }
}
