import 'package:cupertino_ui/cupertino_ui.dart';

import '../../utils/responsive_layout.dart';

/// 统一开关组件（基于 cupertino_ui CupertinoSwitch）
///
/// desktop 和 mobile 共用同一实现，呈现 iOS 原生开关外观：
/// - 选中轨道：随 CupertinoTheme.primaryColor（根 builder 已注入并开启 applyThemeToAll）
/// - 未选中轨道/拇指：Cupertino 原生默认色
/// - 桌面端外层 Transform.scale 缩小至 80%，与设置页行高协调
/// - 移动端保持原始尺寸（scale = 1）
class AdaptSwitch extends StatelessWidget {
  /// 当前开关状态
  final bool value;

  /// 状态变更回调
  final ValueChanged<bool>? onChanged;

  /// 缩放比例（默认根据平台自动设置：桌面端 0.8，移动端 1）
  final double? scale;

  const AdaptSwitch({super.key, required this.value, this.onChanged, this.scale});

  @override
  Widget build(BuildContext context) {
    // 根据屏幕类型自动确定缩放比例：桌面端（expanded）0.8，移动端（compact/medium）1
    final screenType = ScreenTypeProvider.of(context);
    final effectiveScale = scale ?? (screenType == ScreenType.expanded ? 0.8 : 0.9);

    return Transform.scale(
      scale: effectiveScale,
      child: CupertinoSwitch(value: value, onChanged: onChanged),
    );
  }
}
