import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../utils/app_colors.dart';

/// 声音和亮度共用的滑块。Glass 负责拖动、键盘和无障碍调节。
class PlayerLevelSlider extends StatelessWidget {
  const PlayerLevelSlider({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.onEnd,
  });

  /// 各滑块独立刷新，调节一个值时保持另一个滑块和视频画面不变。
  static Widget listenable({
    required String label,
    required ValueListenable<double> level,
    required ValueChanged<double> onChanged,
    required VoidCallback onEnd,
  }) => ValueListenableBuilder<double>(
    valueListenable: level,
    builder: (_, value, _) => PlayerLevelSlider(label: label, value: value, onChanged: onChanged, onEnd: onEnd),
  );

  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    const radius = 6.0;
    final accent = AppColors(context).action;
    return LayoutBuilder(
      builder: (context, box) {
        // 1.29 的 GlassSlider 只处理命中滑轨或滑块的拖动。
        // 用同一坐标范围补上点按和上下留白，内层接管拖动后外层手势会取消。
        final width = box.maxWidth - 2 * radius;
        final rtl = Directionality.of(context) == TextDirection.rtl;
        void changeAt(double x) {
          if (width <= 0) return;
          final position = ((x - radius) / width).clamp(0.0, 1.0);
          onChanged(rtl ? 1 - position : position);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapUp: (details) {
            changeAt(details.localPosition.dx);
            onEnd();
          },
          onHorizontalDragUpdate: (details) => changeAt(details.localPosition.dx),
          onHorizontalDragEnd: (_) => onEnd(),
          child: SizedBox(
            height: 48,
            child: Center(
              child: GlassSlider(
                label: label,
                value: value,
                thumbRadius: radius,
                trackHeight: 4,
                activeColor: accent,
                thumbColor: accent,
                inactiveColor: const Color(0xFF474747),
                onChanged: onChanged,
                onChangeEnd: (_) => onEnd(),
              ),
            ),
          ),
        );
      },
    );
  }
}
