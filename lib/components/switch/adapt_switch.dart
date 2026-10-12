import 'package:cupertino_ui/cupertino_ui.dart';

/// 统一开关组件（基于 cupertino_ui CupertinoSwitch）
///
/// desktop 和 mobile 共用同一实现，呈现 iOS 原生开关外观：
/// - 选中轨道：随 CupertinoTheme.primaryColor（根 builder 已注入并开启 applyThemeToAll）
/// - 未选中轨道/拇指：Cupertino 原生默认色
/// - 外层 Transform.scale 缩小至 80%，与设置页行高协调
class AdaptSwitch extends StatelessWidget {
  /// 当前开关状态
  final bool value;

  /// 状态变更回调
  final ValueChanged<bool>? onChanged;

  /// 缩放比例（默认 0.8，使组件更紧凑）
  final double scale;

  const AdaptSwitch({
    super.key,
    required this.value,
    this.onChanged,
    this.scale = 0.8,
  });

  @override
  Widget build(BuildContext context) {
    return Transform.scale(
      scale: scale,
      child: CupertinoSwitch(value: value, onChanged: onChanged),
    );
  }
}
