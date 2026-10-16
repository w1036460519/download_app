import 'package:cupertino_ui/cupertino_ui.dart';

class AdaptButton extends StatefulWidget {
  final Widget child;

  final Icon? preIcon;

  final Icon? sufIcon;

  final VoidCallback? onPressed;

  final CupertinoButtonSize sizeStyle;

  final Color? color;

  const AdaptButton({
    super.key,
    required this.child,
    this.preIcon,
    this.sufIcon,
    this.onPressed,
    this.sizeStyle = CupertinoButtonSize.large,
    this.color,
  });

  @override
  State<StatefulWidget> createState() => _AdaptButtonState();
}

class _AdaptButtonState extends State<AdaptButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: widget.onPressed != null ? SystemMouseCursors.click : MouseCursor.defer,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: _isHovered
              ? CupertinoColors.tertiarySystemFill.resolveFrom(context)
              : CupertinoColors.secondarySystemFill.resolveFrom(context),
          borderRadius: BorderRadius.circular(8),
        ),
        child: CupertinoButton(
          sizeStyle: widget.sizeStyle,
          onPressed: widget.onPressed,
          color: widget.color,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.preIcon != null) ...[widget.preIcon!, SizedBox(width: 2)],
              widget.child,
              if (widget.sufIcon != null) ...[SizedBox(width: 2), widget.sufIcon!],
            ],
          ),
        ),
      ),
    );
  }
}
