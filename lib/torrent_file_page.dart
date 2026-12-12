import 'package:cupertino_ui/cupertino_ui.dart';

import 'components/file_list.dart';
import 'components/file_list_row.dart';
import 'components/file_operations.dart';
import 'engine/models/task_file.dart';
import 'utils/format_util.dart';

/// 兼容两种路径分隔符，忽略空路径段。
List<String> _pathParts(TaskFile file) => file.path.split(RegExp(r'[/\\]')).where((part) => part.isNotEmpty).toList();

/// 仅缓存结构和列表下标，每次渲染都从最新的文件列表读取进度和选择对象。
class _Entry {
  _Entry(this.name, this.path, {this.isFile = false});

  final String name;
  final String path;
  final bool isFile;
  final List<int> indices = [];
  int size = 0;

  void include(int index, int bytes) {
    indices.add(index);
    size += bytes;
  }
}

typedef _Node = TreeSliverNode<_Entry>;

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
  FileCategory? _category;

  late List<_Node> _tree;
  late Widget _operations;

  @override
  void initState() {
    super.initState();
    _buildTree();
  }

  @override
  void didUpdateWidget(TorrentFilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.files;
    final after = widget.files;
    if (identical(before, after)) return;
    if (before.length != after.length) return _buildTree();
    for (var i = 0; i < after.length; i++) {
      final a = before[i];
      final b = after[i];
      if (a.path != b.path || a.name != b.name || a.totalSize != b.totalSize || a.isDirectory != b.isDirectory) {
        return _buildTree();
      }
    }
  }

  void _buildTree() {
    final roots = <_Node>[];
    final directories = <String, _Node>{};
    // 是否省略公共根目录由所有文件决定，切换分类时层级保持一致。
    String? root;
    var commonRoot = true;
    for (final (index, file) in widget.files.indexed) {
      final parts = _pathParts(file);
      root ??= parts.firstOrNull;
      if (parts.length < 2 || parts.first != root) commonRoot = false;
      if (_category != null && FileCategory.of(file) != _category) continue;
      var children = roots;
      var path = '';
      for (var i = 0; i + 1 < parts.length; i++) {
        final name = parts[i];
        path = path.isEmpty ? name : '$path/$name';
        final directory = directories.putIfAbsent(path, () {
          final node = _Node(_Entry(name, path));
          children.add(node);
          return node;
        });
        directory.content.include(index, file.totalSize);
        children = directory.children;
      }
      final name = file.name.isEmpty ? parts.lastOrNull ?? '' : file.name;
      children.add(_Node(_Entry(name, file.path, isFile: true)..include(index, file.totalSize)));
    }
    // TreeSliverNode 构造时只有非空目录可以展开。
    List<_Node> restore(List<_Node> nodes) => [
      for (final node in nodes)
        if (node.children.isEmpty)
          node
        else
          _Node(node.content, children: restore(node.children), expanded: _expanded.contains(node.content.path)),
    ];
    _tree = restore(commonRoot && roots.isNotEmpty ? roots.single.children : roots);
    _operations = FileOperations(
      files: widget.files,
      category: _category,
      onCategoryChanged: (value) {
        setState(() {
          _category = value;
          _buildTree();
        });
      },
    );
  }

  void _toggleFiles(Iterable<TaskFile> files) {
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
    return Column(
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: _operations),
        Expanded(
          child: FileList<_Entry>(
            tree: _tree,
            rowBuilder: (context, item) {
              final node = item.content;
              final depth = item.depth ?? 0;
              final file = node.isFile ? widget.files[node.indices.single] : null;
              final descendants = node.indices.map((index) => widget.files[index]);
              final int selectedCount = selectable || widget.showSelectionCount
                  ? descendants.where(widget.selected.contains).length
                  : 0;
              final bool expanded = item.isExpanded;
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
                    ? () {
                        TreeSliverController.of(context).toggleNode(item);
                        if (item.isExpanded) {
                          _expanded.add(node.path);
                        } else {
                          _expanded.remove(node.path);
                        }
                      }
                    : widget.onFileTap == null
                    ? null
                    : () => widget.onFileTap?.call(file),
              );
            },
          ),
        ),
      ],
    );
  }
}
