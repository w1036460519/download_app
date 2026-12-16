import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import '../utils/nickname_util.dart';

class ZodiacAvatar extends StatefulWidget {
  const ZodiacAvatar({super.key, required this.animal, required this.size, required this.pageIndex});
  final Zodiac animal;
  final double size;
  final int pageIndex;

  @override
  State<ZodiacAvatar> createState() => _ZodiacAvatarState();
}

class _ZodiacAvatarState extends State<ZodiacAvatar> with SingleTickerProviderStateMixin {
  late final motion = AnimationController(vsync: this);
  double rest = 0;
  late final frames = Animation<double>.fromValueListenable(motion, transformer: (t) => (rest + t) % 1.0);
  bool pendingPlay = false;

  @override
  void didUpdateWidget(ZodiacAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animal != widget.animal) {
      motion.reset();
      motion.duration = null;
    }
    if (oldWidget.pageIndex != widget.pageIndex) play();
  }

  void play() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    // 素材加载期间的切换合并为一次播放。
    pendingPlay = motion.duration == null;
    if (!pendingPlay) motion.forward(from: 0);
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: widget.size,
      child: Lottie.asset(
        'assets/zodiac/${widget.animal.name}.json',
        key: ValueKey(widget.animal),
        controller: frames,
        repeat: false,
        onLoaded: (composition) {
          // 从素材标注的静止帧开始，循环一圈后停在同一帧。
          rest = composition.getMarker('rest')?.start ?? 0.0;
          motion.duration = composition.duration;
          motion.reset();
          if (pendingPlay) {
            pendingPlay = false;
            play();
          }
        },
      ),
    );
  }
}
