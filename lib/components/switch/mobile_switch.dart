import 'package:material_ui/material_ui.dart';

/// 移动端开关 — 封装 Material Switch
///
/// 对外接口与 [DesktopSwitch] 保持一致，供 [AdaptSwitch] 统一调度。
class MobileSwitch extends StatelessWidget {
  /// 当前开关状态
  final bool value;

  /// 状态变更回调
  final ValueChanged<bool>? onChanged;

  /// 语义标签（无障碍）
  final String? semanticLabel;

  const MobileSwitch({
    super.key,
    required this.value,
    this.onChanged,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      child: Switch(value: value, onChanged: onChanged),
    );
  }
}
