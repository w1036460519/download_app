import 'package:cupertino_ui/cupertino_ui.dart';

import '../engine/models/task_file.dart';
import '../utils/file_icon.dart';
import '../utils/app_colors.dart';
import 'file_segment_bar.dart';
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
    this.trailing,
    this.onToggle,
    this.checked,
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
  final Widget? trailing;
  final VoidCallback? onToggle;
  final bool? checked;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors(context);
    final String kind = FileIcon.kindOf(name);
    final String iconKind = isDirectory ? 'folder' : (kind == 'folder' ? 'unknown' : kind);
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
      padding: EdgeInsetsDirectional.fromSTEB(_startPadding(depth), 7, 10, 7),
      child: Row(
        children: [
          SizedBox(
            width: _iconWidth,
            child: Center(child: FileIcon.build(iconKind, colors, size: 36, expanded: expanded)),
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
                          Expanded(child: FileSegmentBar(file: entry)),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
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
              activeColor: CupertinoColors.systemBlue.resolveFrom(context),
              onChanged: (_) => onToggle?.call(),
            ),
        ],
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: row),
    );
  }
}
