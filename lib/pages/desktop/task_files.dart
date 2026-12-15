import 'package:cupertino_ui/cupertino_ui.dart';

import '../../components/local_image_viewer.dart';
import '../../components/local_video_player.dart';
import '../../engine/models/task_file.dart';
import '../../utils/app_colors.dart';
import '../../utils/file_icon.dart';
import '../../utils/format_util.dart';
import 'file_entry.dart';
import 'name_tooltip.dart';

/// 桌面任务文件只展示已选内容。进度刷新时保留展开状态和滚动位置。
class DesktopTaskFiles extends StatefulWidget {
  const DesktopTaskFiles({super.key, required this.files, this.onPlay, this.onViewImage, this.fileAction});
  final List<TaskFile> files;
  final ValueChanged<TaskFile>? onPlay;
  final ValueChanged<TaskFile>? onViewImage;
  final Widget? Function(TaskFile)? fileAction;

  @override
  State<DesktopTaskFiles> createState() => _DesktopTaskFilesState();
}

class _DesktopTaskFilesState extends State<DesktopTaskFiles> {
  late DesktopFileEntry root;
  late List<DesktopFileEntry> rows;

  @override
  void initState() {
    super.initState();
    _loadTree();
  }

  @override
  void didUpdateWidget(DesktopTaskFiles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.files == widget.files) return;
    // 只有文件集合发生变化才重建目录，普通进度回调只更新行上的文件数据。
    if (oldWidget.files.length == widget.files.length) {
      var sameTree = true;
      for (final (i, file) in widget.files.indexed) {
        final old = oldWidget.files[i];
        if (file.path != old.path || file.name != old.name || file.totalSize != old.totalSize) {
          sameTree = false;
          break;
        }
      }
      if (sameTree) return;
    }
    _loadTree();
  }

  void _loadTree() {
    root = DesktopFileEntry.fromFiles(widget.files).displayRoot;
    rows = root.visible().toList();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final style = c.itemMetadataStyle.copyWith(fontSize: 13);
    return ListView.builder(
      padding: EdgeInsets.zero,
      itemExtent: 28,
      itemCount: rows.length,
      itemBuilder: (_, index) {
        final entry = rows[index];
        final file = entry.directory ? null : widget.files[entry.listIndex!];
        final openFile = file == null
            ? null
            : LocalImageViewer.supportsFile(file)
            ? widget.onViewImage
            : LocalVideoPlayer.supportsFile(file)
            ? widget.onPlay
            : null;
        final action = file == null ? null : widget.fileAction?.call(file);
        final indent = (entry.depth - root.depth - 1).clamp(0, 9) * 20.0;
        final content = Row(
          children: [
            SizedBox(width: indent),
            SizedBox(
              width: 18,
              child: entry.directory
                  ? Icon(
                      entry.expanded ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_right,
                      size: 12,
                      color: c.secondary,
                    )
                  : null,
            ),
            SizedBox(
              width: 18,
              child: Center(
                child: FileIcon.build(
                  entry.directory ? 'folder' : FileIcon.kindOf(entry.name),
                  c,
                  size: 15,
                  expanded: entry.directory && entry.expanded,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: DesktopNameTooltip(
                message: entry.relativePath,
                child: Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.copyWith(color: c.label),
                ),
              ),
            ),
            if (entry.directory) Text('${entry.children.length} 项', style: style),
            SizedBox(
              width: 94,
              child: Text(FormatUtil.size(entry.size), textAlign: TextAlign.right, style: style),
            ),
          ],
        );
        return _FileRowHover(
          child: Row(
            children: [
              Expanded(
                child: !entry.directory && openFile == null
                    ? content
                    : CupertinoButton(
                        minimumSize: Size.zero,
                        padding: EdgeInsets.zero,
                        onPressed: () {
                          if (file != null) {
                            openFile!(file);
                            return;
                          }
                          setState(() {
                            entry.expanded = !entry.expanded;
                            rows = root.visible().toList();
                          });
                        },
                        child: content,
                      ),
              ),
              if (widget.fileAction != null) SizedBox(width: 30, child: action),
            ],
          ),
        );
      },
    );
  }
}

class _FileRowHover extends StatefulWidget {
  const _FileRowHover({required this.child});
  final Widget child;

  @override
  State<_FileRowHover> createState() => _FileRowHoverState();
}

class _FileRowHoverState extends State<_FileRowHover> {
  bool hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    return MouseRegion(
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() => hovered = false),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: hovered ? c.label.withValues(alpha: .08) : null,
          border: Border(bottom: BorderSide(width: .5, color: c.separator)),
        ),
        child: widget.child,
      ),
    );
  }
}
