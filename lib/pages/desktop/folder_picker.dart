import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:path/path.dart' as p;

import '../../diagnostics/render_diagnostics.dart';
import '../../utils/app_colors.dart';
import 'name_tooltip.dart';

class DesktopFolderPicker extends StatefulWidget {
  const DesktopFolderPicker({
    super.key,
    required this.current,
    required this.paths,
    required this.enabled,
    required this.onPick,
    required this.onSelect,
  });

  final String? current;
  final List<String> paths;
  final bool enabled;
  final VoidCallback onPick;
  final ValueChanged<String> onSelect;

  @override
  State<DesktopFolderPicker> createState() => _DesktopFolderPickerState();
}

class _DesktopFolderPickerState extends State<DesktopFolderPicker> {
  bool open = false;

  void setOpen(bool value) {
    if (mounted && open != value) setState(() => open = value);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final current = widget.current;
    return LayoutBuilder(
      builder: (context, box) => GlassPopover(
        popoverWidth: box.maxWidth.clamp(340.0, 540.0),
        popoverBorderRadius: 12,
        onOpen: () {
          RenderDiagnostics.mark('menu.folder');
          setOpen(true);
        },
        onClose: () => setOpen(false),
        triggerBuilder: (_, toggle) => DesktopNameTooltip(
          message: current ?? '打开目录',
          child: _FolderButton(
            field: true,
            active: open,
            onTap: !widget.enabled
                ? null
                : current == null
                ? widget.onPick
                : toggle,
            child: Row(
              spacing: 8,
              children: [
                Icon(CupertinoIcons.folder_fill, color: c.action, size: 17),
                Expanded(
                  child: current == null
                      ? Text('选择目录', style: TextStyle(fontSize: 13, color: c.secondary))
                      : _FolderTrail(path: current),
                ),
                AnimatedRotation(
                  duration: const Duration(milliseconds: 150),
                  turns: open ? .5 : 0,
                  child: Icon(CupertinoIcons.chevron_down, size: 12, color: open ? c.action : c.secondary),
                ),
              ],
            ),
          ),
        ),
        contentBuilder: (context, close) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .55),
          child: ListView.builder(
            padding: const EdgeInsets.all(6),
            primary: false,
            shrinkWrap: true,
            itemCount: widget.paths.length,
            itemBuilder: (_, i) {
              final path = widget.paths[i];
              final selected = current == path;
              return DesktopNameTooltip(
                message: path,
                child: Semantics(
                  selected: selected,
                  child: _FolderButton(
                    active: selected,
                    onTap: () {
                      close();
                      widget.onSelect(path);
                    },
                    child: Row(
                      spacing: 10,
                      children: [
                        Icon(CupertinoIcons.folder_fill, size: 20, color: selected ? c.action : c.secondary),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              Text(
                                p.basename(path),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.label),
                              ),
                              Text(
                                path,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, color: c.secondary),
                              ),
                            ],
                          ),
                        ),
                        if (selected) Icon(CupertinoIcons.check_mark, size: 16, color: c.action),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

// 优先保留当前目录名，空间足够时从右向左补齐最近两级父目录。
class _FolderTrail extends StatelessWidget {
  const _FolderTrail({required this.path});
  final String path;

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final name = TextStyle(color: c.label, fontSize: 13, fontWeight: FontWeight.w600);
    final parent = TextStyle(color: c.secondary, fontSize: 12.5, fontWeight: FontWeight.w400);
    final parts = p.split(path);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        );
        double measure(String text, TextStyle style) {
          painter.text = TextSpan(text: text, style: style);
          painter.layout();
          return painter.width.ceilToDouble();
        }

        var remaining = box.maxWidth - measure(parts.last, name);
        var start = parts.length - 1;
        while (start > 1 && start > parts.length - 3) {
          remaining -= measure(parts[start - 1], parent) + 22;
          if (remaining < 0) break;
          start--;
        }
        painter.dispose();
        return Row(
          children: [
            for (int i = start; i < parts.length - 1; i++) ...[
              Text(parts[i], style: parent),
              SizedBox(width: 22, child: Icon(CupertinoIcons.chevron_right, size: 10, color: c.disabled)),
            ],
            Flexible(
              child: Text(parts.last, style: name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        );
      },
    );
  }
}

class _FolderButton extends StatefulWidget {
  const _FolderButton({required this.active, required this.onTap, required this.child, this.field = false});
  final bool field;
  final bool active;
  final VoidCallback? onTap;
  final Widget child;

  @override
  State<_FolderButton> createState() => _FolderButtonState();
}

class _FolderButtonState extends State<_FolderButton> {
  bool hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final field = widget.field;
    return MouseRegion(
      cursor: widget.onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() => hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: field
              ? Color.alphaBlend(c.label.withValues(alpha: hovered ? .055 : 0), c.elevatedSurface)
              : widget.active
              ? c.selectedControl
              : c.label.withValues(alpha: hovered ? .07 : 0),
          border: field
              ? Border.all(
                  color: widget.active
                      ? c.action
                      : hovered
                      ? c.disabled
                      : c.separator,
                  width: 1,
                )
              : null,
        ),
        child: CupertinoButton(
          minimumSize: Size(0, field ? 30 : 50),
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: field ? 0 : 6),
          onPressed: widget.onTap,
          child: widget.child,
        ),
      ),
    );
  }
}
