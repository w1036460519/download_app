import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

class DesktopDiskIcon extends StatelessWidget {
  const DesktopDiskIcon({super.key, required this.color, this.size = 16});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SvgPicture.string(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="black" stroke-width="2" stroke-linejoin="round" stroke-linecap="round">'
    '<path d="M2 14 6 5h12l4 9"/><rect x="2" y="13" width="20" height="7" rx="2"/><path d="M6 16.5h.1M10 16.5h.1"/></svg>',
    width: size,
    height: size,
    excludeFromSemantics: true,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
  );
}
