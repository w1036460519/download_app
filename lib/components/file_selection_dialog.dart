import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../engine/download_wrapper_binding.dart';
import '../utils/format_util.dart';
import '../utils/responsive_layout.dart';
import 'common/colors.dart';
import 'file_tree_list.dart';

/// 文件选择对话框
///
/// 传入 [files] 直接展示文件列表，以树状结构呈现（根目录为标题，第二级起展示）。
/// 默认全部展开，支持折叠/展开目录。
///
/// 内部组合 [FileTreeList] 组件，添加标题栏与底部操作栏（已选统计、全选、快捷筛选）。
///
/// 行为：
/// - 取消返回 null
/// - 确认返回选中的文件索引列表
class FileSelectionDialog extends StatefulWidget {
  /// 对话框标题
  final String title;

  /// 文件列表
  final List<DwFileInfo> files;

  const FileSelectionDialog({super.key, required this.title, required this.files});

  @override
  State<FileSelectionDialog> createState() => _FileSelectionDialogState();
}

class _FileSelectionDialogState extends State<FileSelectionDialog> {
  /// 视频文件扩展名集合
  static const _videoExts = {'mp4', 'avi', 'mkv', 'mov', 'wmv', 'flv', 'webm'};

  /// 音频文件扩展名集合
  static const _audioExts = {'mp3', 'wav', 'flac', 'aac', 'ogg', 'm4a'};

  /// 图片文件扩展名集合
  static const _imageExts = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'svg'};

  /// 文件总数
  int _totalFiles = 0;

  /// 当前选中文件列表（由 FileTreeList 回调同步，初始默认全选）
  List<DwFileInfo> _selectedFiles = [];

  /// 已选文件总大小（遍历选中列表求和，仅在用户操作后触发，成本可接受）
  int get _selectedTotalSize => _selectedFiles.fold(0, (sum, f) => sum + f.size);

  /// 文件列表组件 key（用于调用全选/按类型选等公共方法）
  final GlobalKey<FileTreeListState> _fileListKey = GlobalKey<FileTreeListState>();

  @override
  void initState() {
    super.initState();
    _computeStats();
  }

  /// 从文件列表计算统计信息（初始默认全选）
  void _computeStats() {
    _totalFiles = widget.files.length;
    _selectedFiles = List<DwFileInfo>.from(widget.files);
  }

  /// 确认选择：返回选中文件的索引列表
  void _confirm() {
    final indices = _selectedFiles.map((f) => f.index).toList();
    Navigator.of(context).pop(indices);
  }

  /// 检查是否存在指定类型的文件
  bool _hasFileType(Set<String> extensions) {
    for (final file in widget.files) {
      final name = file.name;
      final fileName = p.basename(name);
      final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : '';
      if (extensions.contains(ext)) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final screenType = ScreenTypeProvider.of(context);
    final brightness = Theme.of(context).brightness;
    final hasQuickOptions = _hasFileType(_videoExts) || _hasFileType(_audioExts) || _hasFileType(_imageExts);
    final labelColor = CupertinoColors.label.resolveFrom(context);
    final separatorColor = AppleColors.separator(brightness);

    return LayoutBuilder(
      builder: (context, constraints) {
        double fileListHeight = constraints.maxHeight * 0.6;
        double dialogWidth = (constraints.maxWidth * 0.8).clamp(0.0, 600.0);
        if (screenType == ScreenType.compact) {
          dialogWidth = constraints.maxWidth;
        }
        return Center(
          child: Container(
            width: dialogWidth,
            constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.85),
            decoration: BoxDecoration(
              color: AppleColors.secondarySystemGroupedBackground(brightness),
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: brightness == Brightness.dark ? 0.5 : 0.15),
                  blurRadius: 20,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 标题
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    _fileListKey.currentState?.rootDirName ?? '选择文件',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: labelColor),
                    textAlign: TextAlign.center,
                  ),
                ),
                // 文件列表 + 快捷选项
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: fileListHeight,
                        child: FileTreeList(
                          key: _fileListKey,
                          files: widget.files,
                          selectionEnabled: true,
                          onSelectionChanged: (files) => setState(() => _selectedFiles = files),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildSingleRow(hasQuickOptions),
                    ],
                  ),
                ),
                Divider(height: 1, color: separatorColor),
                // 操作按钮
                _buildDialogActions(),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 对话框底部操作按钮（取消 / 确定）
  Widget _buildDialogActions() {
    final brightness = Theme.of(context).brightness;
    final primaryColor = CupertinoTheme.of(context).primaryColor;
    final labelColor = CupertinoColors.label.resolveFrom(context);
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: () => Navigator.of(context).pop(null),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: const BorderRadius.only(bottomLeft: Radius.circular(14))),
              child: Text(
                '取消',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: labelColor),
              ),
            ),
          ),
        ),
        Container(width: 0.5, color: AppleColors.separator(brightness)),
        Expanded(
          child: GestureDetector(
            onTap: () => _confirm(),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: const BorderRadius.only(bottomRight: Radius.circular(14))),
              child: Text(
                '确定',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: primaryColor),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 单行布局：已选（左）| 快捷选项 + 全选（右）
  Widget _buildSingleRow(bool hasQuickOptions) {
    final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(context);
    return Row(
      children: [
        // 已选统计（靠左）
        Text(
          '已选：${_selectedFiles.length}个文件 | ${FormatUtil.size(_selectedTotalSize)}',
          style: TextStyle(fontSize: 12, color: secondaryLabelColor),
        ),
        const Spacer(),
        // 快捷选项 + 全选（靠右，空间不足时缩放）
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasQuickOptions) ...[_buildQuickOptions(), const SizedBox(width: 12)],
              _buildSelectAll(),
            ],
          ),
        ),
      ],
    );
  }

  /// 快捷选项组
  Widget _buildQuickOptions() {
    final primaryColor = CupertinoTheme.of(context).primaryColor;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_hasFileType(_videoExts))
          _buildQuickOption(
            icon: CupertinoIcons.video_camera,
            label: '视频',
            color: primaryColor,
            onTap: () => _fileListKey.currentState?.selectByType(_videoExts),
          ),
        if (_hasFileType(_videoExts) && (_hasFileType(_audioExts) || _hasFileType(_imageExts)))
          const SizedBox(width: 6),
        if (_hasFileType(_audioExts))
          _buildQuickOption(
            icon: CupertinoIcons.music_note,
            label: '音乐',
            color: CupertinoColors.systemPurple,
            onTap: () => _fileListKey.currentState?.selectByType(_audioExts),
          ),
        if (_hasFileType(_audioExts) && _hasFileType(_imageExts)) const SizedBox(width: 6),
        if (_hasFileType(_imageExts))
          _buildQuickOption(
            icon: CupertinoIcons.photo,
            label: '图片',
            color: CupertinoColors.systemGreen,
            onTap: () => _fileListKey.currentState?.selectByType(_imageExts),
          ),
      ],
    );
  }

  /// 全选按钮
  Widget _buildSelectAll() {
    final labelColor = CupertinoColors.label.resolveFrom(context);
    final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(context);
    final primaryColor = CupertinoTheme.of(context).primaryColor;
    final count = _selectedFiles.length;
    final allSelected = count == _totalFiles;
    final someSelected = count > 0 && count < _totalFiles;

    return GestureDetector(
      onTap: () {
        final state = _fileListKey.currentState;
        if (state == null) return;
        if (allSelected) {
          state.deselectAll();
        } else {
          state.selectAll();
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '全选',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: labelColor),
            ),
            const SizedBox(width: 6),
            Icon(
              allSelected
                  ? CupertinoIcons.check_mark_circled
                  : someSelected
                  ? CupertinoIcons.minus_circle
                  : CupertinoIcons.circle,
              size: 20,
              color: allSelected || someSelected ? primaryColor : secondaryLabelColor,
            ),
          ],
        ),
      ),
    );
  }

  /// 快捷选项按钮
  Widget _buildQuickOption({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.1)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}
