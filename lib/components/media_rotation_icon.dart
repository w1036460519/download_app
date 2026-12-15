import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// 图片和视频都用目标方向表示旋转后的画面。
class MediaRotationIcon extends StatelessWidget {
  const MediaRotationIcon({super.key, required this.target, required this.color, this.size = 28});

  final Orientation target;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/icons/player/phone-rotate-${target.name}.svg',
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
  );
}
