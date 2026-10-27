import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/common/sizes.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

class HoverGlassButton extends StatefulWidget {
  final IconData? icon;

  final double? iconSize;

  final Color? iconColor;

  final String? text;

  final TextStyle? textStyle;

  final GlassButtonStyle style;

  final double width;

  final double height;

  final VoidCallback onTap;

  const HoverGlassButton({
    super.key,
    this.icon,
    this.iconSize,
    this.textStyle,
    this.style = GlassButtonStyle.filled,
    this.width = 44,
    this.height = 44,
    required this.onTap,
    this.text,
    this.iconColor,
  });

  @override
  State<StatefulWidget> createState() => _HoverGlassButtonState();
}

class _HoverGlassButtonState extends State<HoverGlassButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final scale = AppSizes.getScale();
    TextStyle textStyle = CupertinoTheme.of(context).textTheme.textStyle;
    if (widget.textStyle != null) {
      textStyle = widget.textStyle!;
    }
    final isDark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final nativeGlowColor = isDark ? const Color(0x12FFFFFF) : const Color(0x1AFFFFFF);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedScale(
        scale: _hovering ? 1.1 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: widget.text == null
            ? GlassButton(
                icon: Icon(
                  widget.icon,
                  color: widget.iconColor ?? textStyle.color,
                  size: widget.iconSize ?? widget.height * 0.6 * scale,
                ),
                style: widget.style,
                glowColor: _hovering ? nativeGlowColor : null,
                width: widget.height * scale,
                height: widget.height * scale,
                onTap: widget.onTap,
              )
            : GlassButton.custom(
                style: GlassButtonStyle.prominent,
                height: widget.height * scale,
                width: widget.width * scale,
                onTap: widget.onTap,
                shape: LiquidRoundedRectangle(borderRadius: widget.height * 0.5 * scale),
                child: Text(widget.text!, style: textStyle),
              ),
      ),
    );
  }
}
