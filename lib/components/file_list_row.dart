import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../engine/models/task_file.dart';
import '../utils/file_icon.dart';
import '../utils/app_colors.dart';
import 'list_selection_checkbox.dart';
import 'middle_ellipsis_text.dart';

/// 共用文件行，目录行为和勾选范围由调用方指定。
class FileListRow extends StatelessWidget {
  const FileListRow({
    super.key,
    required this.name,
    this.file,
    this.metadata,
    this.depth = 0,
    this.isDirectory = false,
    this.expanded = false,
    this.showProgress = false,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.onToggle,
    this.checked,
    this.fullWidth = false,
  });

  static const double _iconWidth = 45;
  static const double _iconGap = 8;

  static double _startPadding(int depth) => 10 + 12.0 * depth.clamp(0, 5);

  /// 文件名相对列表起始边的偏移，分割线也使用这个位置。
  static double titleInset(int depth) => _startPadding(depth) + _iconWidth + _iconGap;

  final String name;
  final TaskFile? file;
  final String? metadata;
  final int depth;
  final bool isDirectory;
  final bool expanded;
  final bool showProgress;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? trailing;
  final VoidCallback? onToggle;
  final bool? checked;
  final bool fullWidth;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors(context);
    final String kind = FileIcon.kindOf(name);
    final String iconKind = isDirectory ? 'folder' : (kind == 'folder' ? 'unknown' : kind);
    final icon = FileIcon.fontAwesome(iconKind, expanded: expanded);
    final TaskFile? entry = file;
    final int? downloaded = entry?.totalDone;
    final bool progress =
        showProgress &&
        entry != null &&
        downloaded != null &&
        entry.totalSize > 0 &&
        downloaded < entry.totalSize &&
        entry.prioritize != 0;
    final playback = entry != null && entry.playbackDurationMs > 0
        ? '已播 ${(100 * entry.playbackPositionMs.clamp(0, entry.playbackDurationMs) / entry.playbackDurationMs).round()}%'
        : null;
    final TextStyle metadataStyle = colors.itemMetadataStyle;
    final Widget row = Padding(
      padding: fullWidth
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 8)
          : EdgeInsetsDirectional.fromSTEB(_startPadding(depth), 7, 10, 7),
      child: Row(
        children: [
          SizedBox(
            width: fullWidth ? 36 : _iconWidth,
            child: Center(child: FaIcon(icon, size: 36, color: colors.fileIconColor(iconKind))),
          ),
          const SizedBox(width: _iconGap),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MiddleEllipsisText(name, style: colors.itemNameStyle),
                if (metadata != null || playback != null || progress)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      spacing: 6,
                      children: [
                        if (metadata case final String info)
                          Flexible(
                            child: Text(info, style: metadataStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        if (playback != null)
                          Flexible(
                            child: Text(playback, style: metadataStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        if (progress) ...[
                          Text(
                            '${(100 * downloaded.clamp(0, entry.totalSize) / entry.totalSize).toStringAsFixed(1)}%',
                            style: metadataStyle,
                            maxLines: 1,
                          ),
                          Expanded(child: _segmentBar(entry, colors)),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (fullWidth && (onToggle != null || trailing != null || isDirectory)) const SizedBox(width: _iconGap),
          if (!fullWidth || (onToggle == null && (trailing != null || isDirectory)))
            trailing ??
                SizedBox(
                  width: 20,
                  child: isDirectory
                      ? Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Icon(
                            expanded ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_right,
                            size: 12,
                            color: colors.secondary,
                          ),
                        )
                      : null,
                ),
          if (onToggle != null)
            ListSelectionCheckbox(
              value: checked,
              tristate: true,
              activeColor: colors.action,
              onChanged: (_) => onToggle?.call(),
            ),
        ],
      ),
    );
    if (onTap == null && onLongPress == null) return row;
    if (fullWidth) {
      return _InteractiveFileRow(selected: checked == true, onTap: onTap, onLongPress: onLongPress, child: row);
    }
    return Semantics(
      button: true,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, onLongPress: onLongPress, child: row),
    );
  }

  Widget _segmentBar(TaskFile file, AppColors colors) => ClipRRect(
    borderRadius: BorderRadius.circular(2),
    child: SizedBox(
      height: 4,
      child: LayoutBuilder(
        builder: (context, constraints) => Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: colors.mutedSurface),
            // 区间结束字节也属于该分段，绘制宽度时转换成开区间。
            for (final FileSegment segment in file.segments)
              if (segment.status != FileSegmentStatus.notDownloaded &&
                  segment.end >= segment.start &&
                  segment.start < file.totalSize &&
                  segment.end >= 0)
                Positioned(
                  left: constraints.maxWidth * segment.start.clamp(0, file.totalSize) / file.totalSize,
                  right:
                      constraints.maxWidth *
                      (file.totalSize - (segment.end + 1).clamp(0, file.totalSize)) /
                      file.totalSize,
                  top: 0,
                  bottom: 0,
                  child: ColoredBox(
                    color: segment.status == FileSegmentStatus.downloaded ? colors.action : colors.error,
                  ),
                ),
          ],
        ),
      ),
    ),
  );
}

class _InteractiveFileRow extends StatefulWidget {
  const _InteractiveFileRow({required this.selected, this.onTap, this.onLongPress, required this.child});

  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  State<_InteractiveFileRow> createState() => _InteractiveFileRowState();
}

class _InteractiveFileRowState extends State<_InteractiveFileRow> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    final selected = widget.selected ? colors.action.withValues(alpha: 0.14) : CupertinoColors.transparent;
    final overlay = _pressed ? Color.alphaBlend(colors.pressedOverlay, selected) : selected;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(color: overlay),
          child: widget.child,
        ),
      ),
    );
  }
}
