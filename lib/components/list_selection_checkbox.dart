import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:lottie/lottie.dart';

import '../utils/app_colors.dart';

/// 任务和文件列表共用的圆形勾选框。
class ListSelectionCheckbox extends StatefulWidget {
  const ListSelectionCheckbox({
    super.key,
    required this.value,
    required this.activeColor,
    required this.onChanged,
    this.tristate = false,
  });

  final bool? value;
  final Color activeColor;
  final ValueChanged<bool?> onChanged;
  final bool tristate;

  @override
  State<ListSelectionCheckbox> createState() => _ListSelectionCheckboxState();
}

class _ListSelectionCheckboxState extends State<ListSelectionCheckbox> with SingleTickerProviderStateMixin {
  static const _asset = 'assets/icons/checkmark.circle.fill.json';

  late final _controller = AnimationController(vsync: this, value: widget.value == true ? 1 : 0);
  late final _composition = AssetLottie(_asset).load();

  @override
  void didUpdateWidget(covariant ListSelectionCheckbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) return;

    final target = widget.value == true ? 1.0 : 0.0;
    if (_controller.duration == null ||
        oldWidget.value == null ||
        widget.value == null ||
        MediaQuery.disableAnimationsOf(context)) {
      _controller.value = target;
    } else if (widget.value == true) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Transform.scale(
    scale: 1.25,
    transformHitTests: false,
    child: FutureBuilder<LottieComposition>(
      future: _composition,
      builder: (context, snapshot) {
        final composition = snapshot.data;
        final showAnimation = composition != null && widget.value != null;
        final colors = AppColors(context);
        // 只替换可见图层的颜色，保留遮罩和原始关键帧。
        final delegates = LottieDelegates(
          values: [
            ValueDelegate.color(const ['Blue Fill', 'Fill'], value: widget.activeColor),
            ValueDelegate.strokeColor(const [
              'Empty Ring',
              'Stroke',
            ], value: colors.controlOutline),
          ],
        );
        // 保留原控件的点击区域、键盘交互和三态语义。
        return Stack(
          alignment: Alignment.center,
          children: [
            Opacity(
              opacity: showAnimation ? 0 : 1,
              alwaysIncludeSemantics: true,
              child: CupertinoCheckbox(
                shape: const CircleBorder(),
                tapTargetSize: const Size(44, 20),
                value: widget.value,
                tristate: widget.tristate,
                activeColor: widget.activeColor,
                side: BorderSide(color: colors.controlOutline, width: 1.5),
                onChanged: widget.onChanged,
              ),
            ),
            if (showAnimation)
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: Lottie(
                      composition: composition,
                      controller: _controller..duration = composition.duration,
                      delegates: delegates,
                      width: 23,
                      height: 23,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
