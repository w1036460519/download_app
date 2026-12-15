import 'package:cupertino_ui/cupertino_ui.dart';

import '../../utils/app_colors.dart';

class DesktopNameTooltip extends StatelessWidget {
  const DesktopNameTooltip({super.key, required this.message, required this.child}) : _action = false;
  const DesktopNameTooltip.action({super.key, required this.message, required this.child}) : _action = true;

  final bool _action;
  final String message;
  final Widget child;

  Offset _position(TooltipPositionContext context) {
    // Flutter 按中心点定位。名称提示以文字左边缘为起点，窗口边缘仍由框架避让。
    final shift = _action ? 0.0 : (context.tooltipSize.width - context.targetSize.width) / 2;
    return positionDependentBox(
      size: context.overlaySize,
      childSize: context.tooltipSize,
      target: context.target.translate(shift, 0),
      verticalOffset: context.targetSize.height / 2 + 6,
      preferBelow: !_action,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    return RawTooltip(
      semanticsTooltip: message,
      positionDelegate: _position,
      hoverDelay: const Duration(seconds: 1),
      ignorePointer: true,
      tooltipBuilder: (_, animation) => FadeTransition(
        opacity: animation,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: c.elevatedSurface,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: c.separator),
            boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 8)],
          ),
          child: Text(message, style: TextStyle(fontSize: 13, color: c.label)),
        ),
      ),
      child: child,
    );
  }
}
