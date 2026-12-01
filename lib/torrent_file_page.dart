import 'package:cupertino_ui/cupertino_ui.dart';

import 'components/file_list.dart';
import 'components/file_list_row.dart';
import 'components/file_operations.dart';
import 'engine/models/task_file.dart';
import 'utils/format_util.dart';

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

/// 种子文件树，供种子解析和任务详情使用。
class TorrentFilePage extends StatefulWidget {
  const TorrentFilePage({
    super.key,
    required this.files,
    this.selected = const {},
    this.showSelectionCount = false,
    this.onSelectionChanged,
    this.fileTrailingBuilder,
    this.onFileTap,
  });

  final List<TaskFile> files;
  final Set<TaskFile> selected;
  final bool showSelectionCount;
  final ValueChanged<Set<TaskFile>>? onSelectionChanged;
  final Widget? Function(TaskFile file)? fileTrailingBuilder;
  final ValueChanged<TaskFile>? onFileTap;

  @override
  State<TorrentFilePage> createState() => _TorrentFilePageState();
}

class _TorrentFilePageState extends State<TorrentFilePage> {
  final Set<String> _expanded = {};
  final Set<String> _searchCollapsed = {};
  String _query = '';
  FileCategory? _category;

  bool _isExpanded(String path) => _query.isEmpty ? _expanded.contains(path) : !_searchCollapsed.contains(path);

  void _toggleFiles(List<TaskFile> files) {
    final next = {...widget.selected};
    if (files.every(next.contains)) {
      next.removeAll(files);
    } else {
      next.addAll(files);
    }
    widget.onSelectionChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final bool selectable = widget.onSelectionChanged != null;
    final List<TaskFile> visible = widget.files
        .where(
          (file) =>
              (_category == null || FileCategory.of(file) == _category) && file.name.toLowerCase().contains(_query),
        )
        .toList();
    final roots = TorrentFileNode.buildTree(widget.files);
    final filtered = _category == null && _query.isEmpty ? roots : TorrentFileNode.buildTree(visible);
    // 用完整树判断是否省略顶层目录，避免搜索时改变展示层级。
    final displayRoots = roots.length == 1 && !roots.single.isFile && filtered.isNotEmpty
        ? filtered.single.children
        : filtered;
    final rows = <({TorrentFileNode node, int depth})>[];
    void appendRows(List<TorrentFileNode> nodes, int depth) {
      for (final node in nodes) {
        rows.add((node: node, depth: depth));
        if (!node.isFile && _isExpanded(node.path)) appendRows(node.children, depth + 1);
      }
    }

    appendRows(displayRoots, 0);
    // 窗口较矮或键盘弹出时，搜索和筛选区域也能滚动。
    return NestedScrollView(
      headerSliverBuilder: (context, innerBoxIsScrolled) => [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FileOperations(
              files: widget.files,
              category: _category,
              onQueryChanged: (value) => setState(() {
                _query = value.trim().toLowerCase();
                _searchCollapsed.clear();
              }),
              onCategoryChanged: (value) => setState(() => _category = value),
              secondaryLabel: selectable ? '反选' : null,
              onSelectAll: visible.isEmpty
                  ? null
                  : () => widget.onSelectionChanged?.call({...widget.selected, ...visible}),
              onSecondary: visible.isEmpty
                  ? null
                  : () {
                      final next = {...widget.selected};
                      for (final file in visible) {
                        if (!next.remove(file)) next.add(file);
                      }
                      widget.onSelectionChanged?.call(next);
                    },
            ),
          ),
        ),
      ],
      body: FileList(
        itemCount: rows.length,
        depthAt: (index) => rows[index].depth,
        itemBuilder: (_, index) {
          final (:node, :depth) = rows[index];
          final TaskFile? file = node.file;
          final descendants = node.files;
          final int selectedCount = selectable || widget.showSelectionCount
              ? descendants.where(widget.selected.contains).length
              : 0;
          final bool expanded = file == null && _isExpanded(node.path);
          return FileListRow(
            name: node.name,
            file: file,
            metadata: file != null
                ? FormatUtil.size(node.size)
                : widget.showSelectionCount
                ? '${FormatUtil.size(node.size)} · $selectedCount/${descendants.length} 项'
                : '${descendants.length} 项 · ${FormatUtil.size(node.size)}',
            depth: depth,
            isDirectory: file == null,
            expanded: expanded,
            showProgress: !selectable,
            trailing: !selectable && file != null ? widget.fileTrailingBuilder?.call(file) : null,
            checked: selectedCount == 0 ? false : (selectedCount == descendants.length ? true : null),
            onToggle: selectable ? () => _toggleFiles(descendants) : null,
            onTap: file == null
                ? () => setState(() {
                    final toggled = _query.isEmpty ? _expanded : _searchCollapsed;
                    if (!toggled.remove(node.path)) toggled.add(node.path);
                  })
                : widget.onFileTap == null
                ? null
                : () => widget.onFileTap?.call(file),
          );
        },
      ),
    );
  }
}
