import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../engine/models/task_file.dart';
import '../utils/file_icon.dart';
import '../utils/format_util.dart';
import 'download_colors.dart';
import 'middle_ellipsis_text.dart';

/// 兼容两种路径分隔符，忽略空路径段。
List<String> _pathParts(TaskFile file) => file.path.split(RegExp(r'[/\\]')).where((part) => part.isNotEmpty).toList();

/// 种子清单中的文件或目录节点。
class TorrentFileNode {
  TorrentFileNode._(this.name, this.path, {this.file});

  final String name;

  /// 节点的任务内路径，目录路径也用于记录展开状态。
  final String path;

  /// 叶节点保留原始文件信息，供勾选和提交下载使用。
  final TaskFile? file;
  final List<TorrentFileNode> _children = <TorrentFileNode>[];

  /// 按名称查找当前层的目录，便于建树时复用节点。
  final Map<String, TorrentFileNode> _directories = <String, TorrentFileNode>{};

  /// 目录下所有后代文件，用于整组勾选。
  final List<TaskFile> _files = <TaskFile>[];
  int _size = 0;

  bool get isFile => file != null;

  /// 文件大小或所有后代文件的总大小，单位为字节。
  int get size => _size;

  /// 直接子节点数，包含文件与目录。
  int get childCount => _children.length;

  List<TorrentFileNode> get children => List.unmodifiable(_children);

  List<TaskFile> get files => List.unmodifiable(_files);

  /// 从路径首段开始逐层建目录，末段对应文件。
  static List<TorrentFileNode> buildTree(Iterable<TaskFile> files) {
    final TorrentFileNode tree = TorrentFileNode._('', '');
    for (final TaskFile file in files) {
      final List<String> parts = _pathParts(file);
      TorrentFileNode parent = tree;
      for (final String name in parts.take(parts.isEmpty ? 0 : parts.length - 1)) {
        final TorrentFileNode directory = parent._directories.putIfAbsent(name, () {
          final String path = parent.path.isEmpty ? name : '${parent.path}/$name';
          final TorrentFileNode node = TorrentFileNode._(name, path);
          parent._children.add(node);
          return node;
        });
        directory._size += file.totalSize;
        directory._files.add(file);
        parent = directory;
      }
      parent._children.add(
        TorrentFileNode._(file.name.isEmpty && parts.isNotEmpty ? parts.last : file.name, file.path, file: file)
          .._size = file.totalSize
          .._files.add(file),
      );
    }
    return tree.children;
  }
}

enum _Category {
  video('视频'),
  image('图片'),
  other('其他');

  const _Category(this.label);
  final String label;

  Color color(DownloadColors colors) => switch (this) {
    video => colors.videoAccent,
    image => colors.imageAccent,
    other => colors.otherAccent,
  };

  static _Category of(TaskFile file) {
    final String extension = file.name.split('.').last.toLowerCase();
    if (const {'mp4', 'mkv', 'mov', 'avi', 'webm', 'm4v', 'ts'}.contains(extension)) return video;
    if (const {'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'bmp', 'svg'}.contains(extension)) return image;
    return other;
  }
}

typedef _FileRow = ({TorrentFileNode node, int depth});

/// 文件类型分布、搜索、筛选和目录列表。可在只读详情中省略选择回调。
class TorrentFileDetails extends StatefulWidget {
  const TorrentFileDetails({
    super.key,
    required this.files,
    this.roots,
    this.selected = const {},
    this.onSelectionChanged,
  });

  final List<TaskFile> files;

  /// 调用方可传入已构建的完整节点树。
  final List<TorrentFileNode>? roots;
  final Set<TaskFile> selected;
  final ValueChanged<Set<TaskFile>>? onSelectionChanged;

  @override
  State<TorrentFileDetails> createState() => _TorrentFileDetailsState();
}

class _TorrentFileDetailsState extends State<TorrentFileDetails> {
  final Set<String> _expanded = {};

  /// 搜索时默认展开匹配目录，这里记录手动收起的目录。
  final Set<String> _searchCollapsed = {};
  String _query = '';
  _Category? _category;

  void _toggleFiles(Iterable<TaskFile> files) {
    final Set<TaskFile> next = {...widget.selected};
    if (files.every(next.contains)) {
      next.removeAll(files);
    } else {
      next.addAll(files);
    }
    widget.onSelectionChanged?.call(next);
  }

  Widget _checkbox(Iterable<TaskFile> files, DownloadColors colors) {
    final int count = files.where(widget.selected.contains).length;
    final bool? value = count == 0 ? false : (count == files.length ? true : null);
    return CupertinoCheckbox(
      value: value,
      tristate: true,
      activeColor: colors.action,
      onChanged: (_) => _toggleFiles(files),
    );
  }

  @override
  Widget build(BuildContext context) {
    final DownloadColors colors = DownloadColors(context);
    final Color themeColor = colors.action;
    // 类似 Material 的选中容器，用低浓度主题色区分选中状态。
    final Color selectedBackground = colors.selectedControl;
    final bool selectable = widget.onSelectionChanged != null;
    final Map<_Category, int> counts = {for (final _Category category in _Category.values) category: 0};
    final Map<_Category, int> sizes = {for (final _Category category in _Category.values) category: 0};
    final List<TorrentFileNode> roots = widget.roots ?? TorrentFileNode.buildTree(widget.files);
    final List<TaskFile> visible = <TaskFile>[];
    for (final TaskFile file in widget.files) {
      final _Category category = _Category.of(file);
      counts[category] = counts[category]! + 1;
      sizes[category] = sizes[category]! + file.totalSize;
      if (_category != null && _category != category) continue;
      if (!file.name.toLowerCase().contains(_query)) continue;
      visible.add(file);
    }

    final List<TorrentFileNode> filteredRoots = _category == null && _query.isEmpty
        ? roots
        : TorrentFileNode.buildTree(visible);
    // 根据完整节点树判断是否省略根目录，避免筛选时改变层级。
    final List<TorrentFileNode> displayRoots = roots.length == 1 && !roots.single.isFile && filteredRoots.isNotEmpty
        ? filteredRoots.single.children
        : filteredRoots;
    final List<_FileRow> rows = <_FileRow>[];
    // 按展开状态将节点树展平成列表行。
    void appendRows(List<TorrentFileNode> nodes, int depth) {
      for (final TorrentFileNode node in nodes) {
        rows.add((node: node, depth: depth));
        if (!node.isFile && _isExpanded(node.path)) appendRows(node.children, depth + 1);
      }
    }

    appendRows(displayRoots, 0);
    final List<_Category> segments = _Category.values.where((category) => sizes[category]! > 0).toList();
    final List<_Category?> filters = <_Category?>[null, ..._Category.values];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 8,
            child: ColoredBox(
              color: colors.segment,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int index = 0; index < segments.length; index++) ...[
                    if (index > 0) SizedBox(width: 2, child: ColoredBox(color: colors.panel)),
                    Expanded(
                      flex: sizes[segments[index]]!,
                      child: ColoredBox(color: segments[index].color(colors)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (final _Category category in _Category.values)
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '● ',
                      style: TextStyle(color: category.color(colors)),
                    ),
                    TextSpan(text: '${category.label} ${FormatUtil.size(sizes[category]!)}'),
                  ],
                ),
                style: TextStyle(color: colors.secondary, fontSize: 12),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: CupertinoSearchTextField(
                placeholder: '搜索文件名',
                backgroundColor: colors.surface,
                style: TextStyle(color: colors.label, fontSize: 16, fontWeight: FontWeight.w500),
                placeholderStyle: TextStyle(
                  color: colors.secondary.withValues(alpha: 0.6),
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
                onChanged: (value) => setState(() {
                  _query = value.trim().toLowerCase();
                  _searchCollapsed.clear();
                }),
              ),
            ),
            if (selectable) ...[
              const SizedBox(width: 6),
              _action(
                '全选',
                colors,
                visible.isEmpty
                    ? null
                    : () {
                        widget.onSelectionChanged?.call({...widget.selected, ...visible});
                      },
              ),
              const SizedBox(width: 6),
              _action(
                '反选',
                colors,
                visible.isEmpty
                    ? null
                    : () {
                        final Set<TaskFile> next = {...widget.selected};
                        for (final TaskFile file in visible) {
                          if (!next.remove(file)) next.add(file);
                        }
                        widget.onSelectionChanged?.call(next);
                      },
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final _Category? category in filters)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: CupertinoButton.filled(
                    borderRadius: const BorderRadius.all(Radius.circular(8)),
                    sizeStyle: CupertinoButtonSize.small,
                    color: _category == category ? selectedBackground : colors.segment,
                    onPressed: () => setState(() => _category = category),
                    child: Text(
                      '${category?.label ?? '全部'} ${category == null ? widget.files.length : counts[category]}',
                      style: TextStyle(
                        color: _category == category ? themeColor : colors.secondary,
                        fontSize: 14,
                        fontWeight: _category == category ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: ColoredBox(
              color: colors.surface,
              child: rows.isEmpty
                  ? Center(
                      child: Text('没有匹配的文件', style: TextStyle(color: colors.secondary, fontSize: 13)),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.zero,
                      itemCount: rows.length,
                      itemBuilder: (context, index) => _buildRow(rows[index], colors, selectable),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _action(String label, DownloadColors colors, VoidCallback? callback) => CupertinoButton.filled(
    borderRadius: const BorderRadius.all(Radius.circular(8)),
    color: colors.segment,
    disabledColor: colors.segment,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    minimumSize: const Size(44, 44),
    foregroundColor: callback == null ? colors.disabled : colors.secondary,
    onPressed: callback,
    child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
  );

  bool _isExpanded(String path) => _query.isEmpty ? _expanded.contains(path) : !_searchCollapsed.contains(path);

  Widget _buildRow(_FileRow row, DownloadColors colors, bool selectable) => LayoutBuilder(
    builder: (context, constraints) {
      final double indent = 8.0 + 12.0 * row.depth.clamp(0, 5);
      final TorrentFileNode node = row.node;
      final String? folder = node.isFile ? null : node.path;
      final TaskFile? file = node.file;
      final _Category? category = file == null ? null : _Category.of(file);
      final bool expanded = folder != null && _isExpanded(folder);
      final String kind = switch (category) {
        null => 'folder',
        _Category.video => 'video',
        _Category.image => 'image',
        _Category.other => FileIcon.kindOf(node.name),
      };
      final FaIconData icon = FileIcon.fontAwesome(
        file != null && kind == 'folder' ? 'unknown' : kind,
        expanded: expanded,
      );
      final Color iconColor = switch (category) {
        _Category.video || _Category.image => category!.color(colors),
        _Category.other => colors.secondary,
        null => colors.action,
      };
      final double availableWidth = constraints.maxWidth - (selectable ? 44 : 0);
      final String size = FormatUtil.size(node.size);
      // 各层共用列表宽度判断，缩进只占用名称区域。
      final String? metadata = availableWidth >= 340 && folder != null
          ? '${node.files.length} 项 · $size'
          : availableWidth >= 275
          ? size
          : null;
      final Widget name = SizedBox(
        height: 44,
        child: Row(
          children: [
            SizedBox(
              width: 18,
              child: folder == null
                  ? null
                  : Icon(
                      expanded ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_right,
                      size: 12,
                      color: colors.secondary,
                    ),
            ),
            SizedBox(
              width: 18,
              child: Center(child: FaIcon(icon, size: 16, color: iconColor)),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: MiddleEllipsisText(
                node.name,
                style: TextStyle(color: colors.label, fontSize: 14, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      );
      return Container(
        padding: EdgeInsetsDirectional.only(start: indent, end: 8),
        child: Row(
          children: [
            Expanded(
              child: folder == null
                  ? name
                  : Semantics(
                      expanded: expanded,
                      child: CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => setState(() {
                          final Set<String> toggled = _query.isEmpty ? _expanded : _searchCollapsed;
                          if (!toggled.remove(folder)) toggled.add(folder);
                        }),
                        child: name,
                      ),
                    ),
            ),
            if (metadata != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: Text(
                  metadata,
                  style: TextStyle(color: colors.secondary, fontSize: 12, fontWeight: FontWeight.w500),
                ),
              ),
            if (selectable) _checkbox(node.files, colors),
          ],
        ),
      );
    },
  );
}
