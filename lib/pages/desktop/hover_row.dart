import 'package:cupertino_ui/cupertino_ui.dart';

import '../../utils/app_colors.dart';

class DesktopHoverRow extends StatefulWidget {
  const DesktopHoverRow({super.key, required this.selected, required this.builder, this.onTap});

  final bool selected;
  final VoidCallback? onTap;
  final Widget Function(bool hovered) builder;

  @override
  State<DesktopHoverRow> createState() => _DesktopHoverRowState();
}

class _DesktopHoverRowState extends State<DesktopHoverRow> {
  bool hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final content = DecoratedBox(
      decoration: BoxDecoration(
        color: widget.selected
            ? c.selectedControl
            : hovered
            ? c.label.withValues(alpha: .06)
            : null,
        borderRadius: widget.selected ? BorderRadius.circular(8) : null,
        border: widget.selected ? null : Border(bottom: BorderSide(color: c.separator, width: .5)),
      ),
      child: widget.builder(hovered),
    );
    return MouseRegion(
      cursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() => hovered = false),
      child: widget.onTap == null
          ? content
          : GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onTap, child: content),
    );
  }
}
