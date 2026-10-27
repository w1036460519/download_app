import 'package:cupertino_ui/cupertino_ui.dart';

class HoverWidget extends StatefulWidget {
  final Widget child;

  const HoverWidget({super.key, required this.child});

  @override
  State<StatefulWidget> createState() => _HoverWidgetState();
}

class _HoverWidgetState extends State<HoverWidget> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: _hovering ? CupertinoColors.systemFill.resolveFrom(context) : CupertinoColors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: widget.child,
      ),
    );
  }
}
