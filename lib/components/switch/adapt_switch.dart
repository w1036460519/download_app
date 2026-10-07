import 'package:material_ui/material_ui.dart';

import '../common/colors.dart';

/// 统一开关组件（基于 material_ui Switch）
///
/// desktop 和 mobile 共用同一实现，
/// 拇指形状为椭圆形（与原生 Switch 一致）。
///
/// 参考截图选项 1：最简洁的原生 Switch 外观。
class AdaptSwitch extends StatelessWidget {
  /// 当前开关状态
  final bool value;

  /// 状态变更回调
  final ValueChanged<bool>? onChanged;

  /// 语义标签
  final String? semanticLabel;

  /// 缩放比例（默认 0.8，使组件更紧凑）
  final double scale;

  const AdaptSwitch({
    super.key,
    required this.value,
    this.onChanged,
    this.semanticLabel,
    this.scale = 0.8,
  });

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;

    return Transform.scale(
      scale: scale,
      child: Switch(
        value: value,
        onChanged: onChanged,
        // 拇指颜色
        thumbColor: WidgetStateProperty.all(
          brightness == Brightness.dark
              ? const Color(0xFFE2E2E2)
              : const Color(0xFFFFFFFF),
        ),
        // 未激活轨道颜色：深色(58,58,58) 浅色(223,223,223)
        inactiveTrackColor: brightness == Brightness.dark
            ? const Color(0xFF3A3A3A)
            : const Color(0xFFDFDFDF),
        // 选中轨道颜色
        activeTrackColor: AppleColors.systemBlue(brightness),
        // 边框宽度/颜色
        trackOutlineWidth: WidgetStateProperty.all(2.0),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          return Colors.transparent;
        }),
      ),
    );
  }
}
