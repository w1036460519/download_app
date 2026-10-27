import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:path/path.dart' as p;

import '../engine/download_wrapper_binding.dart';
import '../utils/format_util.dart';

/// 树节点（文件或目录）
class _FileTreeNode {
  /// 节点名称
  final String name;

  /// 节点路径
  final String path;

  /// 关联的文件信息
  final DwFileInfo? fileInfo;

  /// 节点绝对深度
  final int depth;

  /// 子节点
  final List<_FileTreeNode> children;

  /// 父节点
  _FileTreeNode? parent;

  /// 目录下文件总数
  int fileCount = 0;

  /// 目录下文件总大小
  int totalSize = 0;

  /// 文件大小
  int get fileSize => fileInfo?.size ?? 0;

  /// 文件索引
  int? get fileIndex => fileInfo?.index;

  /// 是否为目录
  bool get isDirectory => children.isNotEmpty;

  /// 直接子项数（子目录 + 子文件）
  int get directChildCount => children.length;

  /// 子树内已选中文件数
  int selectedCount = 0;

  /// 子树内已选中文件总大小
  int selectedSize = 0;

  _FileTreeNode(this.name, this.path, this.fileInfo, [this.depth = 0, this.parent]) : children = <_FileTreeNode>[];
}

/// 文件树列表组件
///
/// 以树状结构展示 torrent 文件列表，支持目录展开/折叠。
/// 通过 [selectionEnabled] 控制是否启用文件选择功能：
/// - 启用时：显示勾选框，支持全选、按类型筛选等交互，并通过 [onSelectionChanged] 回调通知选中状态。
/// - 禁用时：纯展示模式，不显示勾选框，点击目录仅展开/折叠。
///
/// 默认行为：启用选择且未指定 [initialSelection] 时，默认全选所有文件。
class FileTreeList extends StatefulWidget {
  /// 文件列表数据
  final List<DwFileInfo> files;

  /// 是否启用文件选择模式
  ///
  /// - `true`（默认）：显示勾选框，支持选择交互
  /// - `false`：纯展示，不显示勾选框，点击文件无反应
  final bool selectionEnabled;

  /// 选择变更回调
  ///
  /// 仅 [selectionEnabled] 为 `true` 时生效，用户操作改变选中状态后触发，
  /// 携带当前选中的文件信息列表（由选中节点集合提取，天然无重复）。
  /// 不在初始化时触发，仅响应用户交互。
  final ValueChanged<List<DwFileInfo>>? onSelectionChanged;

  /// 初始选中文件索引集合
  ///
  /// 为 null 时默认全选所有文件。
  /// 传入空集合则初始不选中任何文件。
  final Set<int>? initialSelection;

  const FileTreeList({
    super.key,
    required this.files,
    this.selectionEnabled = true,
    this.onSelectionChanged,
    this.initialSelection,
  });

  @override
  State<FileTreeList> createState() => FileTreeListState();
}

/// [FileTreeList] 状态
///
/// 提供全选、按类型筛选等公共方法，可通过 GlobalKey 从外部调用。
class FileTreeListState extends State<FileTreeList> {
  /// 公共根目录名称（供对话框标题使用，通过 GlobalKey 读取）
  String rootDirName = '';

  /// 树根节点
  _FileTreeNode? _treeRoot;

  /// 展开的目录路径集合
  final Set<String> _expandedDirs = {};
  final Set<String> _hoveredPaths = {};
  final Set<String> _pressedPaths = {};

  /// 选中的文件节点集合（唯一选中真源，目录聚合缓存由其派生）
  final Set<_FileTreeNode> _selectedNodes = {};

  /// 文件索引 → 节点映射（initialSelection 快速定位用）
  final Map<int, _FileTreeNode> _nodesByIndex = {};

  /// 滚动控制器（CupertinoScrollbar 需要显式绑定）
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _buildTree();
    final root = _treeRoot;
    if (root == null) return;
    if (widget.selectionEnabled) {
      if (widget.initialSelection != null) {
        // 按初始选中索引定位节点
        for (final index in widget.initialSelection!) {
          final node = _nodesByIndex[index];
          if (node != null) _selectedNodes.add(node);
        }
      } else {
        // 默认全选
        _setLeavesSelected(root, true);
      }
    }
    // 全量修正树统计（文件总数/总大小 + 选中聚合）
    _propagateDown(root);
    // 推送初始选中状态给调用方（延迟到构建完成后，避免 setState during build）
    WidgetsBinding.instance.addPostFrameCallback((_) => _notifySelection());
  }

  /// 通知外部选择状态变更（仅选择模式下生效）
  ///
  /// 遍历选中节点集合提取文件信息，成本 O(选中数)；
  /// 集合仅含叶子文件节点且引用唯一，提取结果天然无重复。
  void _notifySelection() {
    if (!widget.selectionEnabled || widget.onSelectionChanged == null) return;
    final selectedFiles = <DwFileInfo>[];
    for (final node in _selectedNodes) {
      final info = node.fileInfo;
      if (info != null) selectedFiles.add(info);
    }
    widget.onSelectionChanged!(selectedFiles);
    debugPrint('已选文件索引: ${selectedFiles.map((f) => f.index).toList()}');
  }

  /// 包装 setState 并自动通知选择变更
  void _updateSelection() {
    setState(() {});
    _notifySelection();
  }

  // ─── 公共方法（供外部通过 GlobalKey 调用） ───

  /// 全选所有文件
  void selectAll() {
    if (!widget.selectionEnabled) return;
    final root = _treeRoot;
    if (root != null) {
      _setSubtreeSelected(root, true);
    }
    _updateSelection();
  }

  /// 取消全选
  void deselectAll() {
    if (!widget.selectionEnabled) return;
    final root = _treeRoot;
    if (root != null) {
      _setSubtreeSelected(root, false);
    }
    _updateSelection();
  }

  /// 按文件类型选择（如视频、音频、图片）
  void selectByType(Set<String> extensions) {
    if (!widget.selectionEnabled) return;
    final root = _treeRoot;
    if (root == null) return;
    _selectedNodes.clear();
    _collectByType(root, extensions);
    // 部分选中不走增量，全量修正统计
    _propagateDown(root);
    _updateSelection();
  }

  // ─── 树构建 ───

  /// 从文件路径构建树结构
  ///
  /// 1. Map O(1) 完整建树（从根目录开始，不跳过任何层级），维护 parent 指针与索引映射
  /// 2. 排序 + 分析顶层节点集合，沿单子目录链下探确定 rootDirName
  ///
  /// 统计不在本方法内计算：选中状态在 initState 设置完成后，
  /// 由 [_propagateDown] 一次性修正全部聚合缓存。
  void _buildTree() {
    final files = widget.files;
    if (files.isEmpty) return;

    // Map 建树：仅目录需要索引，文件直接挂父节点
    final dirMap = <String, _FileTreeNode>{};
    final root = _FileTreeNode('', '', null);

    for (final file in files) {
      final parts = p.split(file.name);
      _FileTreeNode parent = root;
      String dirKey = '';

      // 只遍历目录段（不含最后的文件名），目录绝对深度 = 段索引
      for (int i = 0; i < parts.length - 1; i++) {
        final part = parts[i];
        dirKey = dirKey.isEmpty ? part : p.join(dirKey, part);
        var dir = dirMap[dirKey];
        if (dir == null) {
          dir = _FileTreeNode(part, dirKey, null, i, parent);
          dirMap[dirKey] = dir;
          parent.children.add(dir);
        }
        parent = dir;
      }
      // 文件节点直接挂到最终 parent 下（绝对深度 = 路径段数 - 1），并登记索引映射
      final fileNode = _FileTreeNode(p.basename(file.name), file.name, file, parts.length - 1, parent);
      parent.children.add(fileNode);
      _nodesByIndex[file.index] = fileNode;
    }

    _sortTree(root);

    // 分析顶层节点集合，确定 rootDirName
    _determineRootDir(root);

    _treeRoot = root;
  }

  /// 分析顶层节点集合，沿单子目录链下探确定 rootDirName
  ///
  /// - 顶层多个节点 → 无公共根目录，rootDirName 为空
  /// - 顶层单个目录节点 → 沿单子节点链向下走，直到分叉或遇到文件
  /// - 最终将虚拟根提升到 collapsed 层，展示时跳过已折叠的前缀
  void _determineRootDir(_FileTreeNode root) {
    if (root.children.length != 1) {
      // 多个顶层节点或空树 → 无公共根目录
      return;
    }

    final parts = <String>[];
    var current = root.children.first;

    // 沿单子节点链向下走：当前节点是目录且只有一个子节点
    while (current.isDirectory && current.children.length == 1) {
      parts.add(current.name);
      current = current.children.first;
    }

    // 收缩：current 是目录（即使多子）也应折叠；current 是文件则挂到 root
    if (current.isDirectory) {
      parts.add(current.name);
      for (final child in current.children) {
        child.parent = root;
      }
      root.children
        ..clear()
        ..addAll(current.children);
    } else if (parts.isNotEmpty) {
      // current 是文件但经过了目录链
      current.parent = root;
      root.children
        ..clear()
        ..add(current);
    } else {
      // current 是文件且没有经过任何目录 → 无公共根
      rootDirName = '选择';
      return;
    }

    rootDirName = p.joinAll(parts);
    // root 聚合值交由后置的 _propagateDown 统一计算
  }

  /// 向下传播：重算以 node 为根的子树统计（后序遍历）
  ///
  /// 初始化、全选/全不选、按类型选择等批量场景传根节点全量修正。
  void _propagateDown(_FileTreeNode node) {
    for (final child in node.children) {
      if (child.isDirectory) _propagateDown(child);
    }
    _aggregateInto(node);
  }

  /// 聚合原语：把直接子级汇总进 node 的四个统计字段
  ///
  /// 子目录聚合值必须已正确（先经 [_propagateDown] 修正）；
  /// 叶子文件的选中状态以 [_selectedNodes] 为唯一真源。
  void _aggregateInto(_FileTreeNode node) {
    int fileCount = 0;
    int totalSize = 0;
    int selectedCount = 0;
    int selectedSize = 0;
    for (final child in node.children) {
      if (child.isDirectory) {
        fileCount += child.fileCount;
        totalSize += child.totalSize;
        selectedCount += child.selectedCount;
        selectedSize += child.selectedSize;
      } else {
        fileCount += 1;
        totalSize += child.fileSize;
        if (_selectedNodes.contains(child)) {
          selectedCount += 1;
          selectedSize += child.fileSize;
        }
      }
    }
    node.fileCount = fileCount;
    node.totalSize = totalSize;
    node.selectedCount = selectedCount;
    node.selectedSize = selectedSize;
  }

  /// 向上修正：从 node.parent 起逐层浅聚合祖先链
  ///
  /// 仅聚合直接子级的现成缓存，不递归展开兄弟子树。
  void _propagateUp(_FileTreeNode node) {
    _FileTreeNode? cur = node.parent;
    while (cur != null) {
      _aggregateInto(cur);
      cur = cur.parent;
    }
  }

  /// 递归排序：目录在前、文件在后，同级按名称字母序
  void _sortTree(_FileTreeNode node) {
    if (!node.isDirectory) return;
    node.children.sort((a, b) {
      if (a.isDirectory != b.isDirectory) {
        return a.isDirectory ? -1 : 1; // 目录在前
      }
      return a.name.compareTo(b.name);
    });
    for (final child in node.children) {
      _sortTree(child);
    }
  }

  // ─── 选择操作 ───

  /// 统一变更入口：设置节点（文件或目录子树）选中状态
  ///
  /// 向下：目录节点遍历子树设置全部叶子，并重算子树聚合缓存；
  /// 向上：从变更节点起逐层浅聚合，修正全部祖先缓存。
  void _setSubtreeSelected(_FileTreeNode node, bool select) {
    if (node.isDirectory) {
      _setLeavesSelected(node, select);
      _propagateDown(node);
    } else {
      _setLeafSelected(node, select);
    }
    _propagateUp(node);
  }

  /// 遍历子树设置全部叶子文件的选中状态
  void _setLeavesSelected(_FileTreeNode node, bool select) {
    if (!node.isDirectory) {
      _setLeafSelected(node, select);
      return;
    }
    for (final child in node.children) {
      _setLeavesSelected(child, select);
    }
  }

  /// 设置单个叶子文件的选中状态（集合为唯一选中真源）
  void _setLeafSelected(_FileTreeNode node, bool select) {
    if (node.fileIndex == null) return;
    if (select) {
      _selectedNodes.add(node);
    } else {
      _selectedNodes.remove(node);
    }
  }

  void _collectByType(_FileTreeNode node, Set<String> extensions) {
    if (!node.isDirectory) {
      if (extensions.contains(FileUtil.getExtension(node.name)) && node.fileIndex != null) {
        _selectedNodes.add(node);
      }
      return;
    }
    for (final child in node.children) {
      _collectByType(child, extensions);
    }
  }

  /// 切换单个文件选中状态
  void _toggleFile(_FileTreeNode node) {
    _setSubtreeSelected(node, !_selectedNodes.contains(node));
    _updateSelection();
  }

  /// 切换目录展开/折叠
  void _toggleDir(String dirPath) {
    setState(() {
      if (_expandedDirs.contains(dirPath)) {
        _expandedDirs.remove(dirPath);
      } else {
        _expandedDirs.add(dirPath);
      }
    });
  }

  // ─── 树扁平化 ───

  /// 扁平化树为节点列表（仅包含展开的节点，深度优先顺序）
  List<_FileTreeNode> _flattenTree() {
    final root = _treeRoot;
    if (root == null) return [];
    final result = <_FileTreeNode>[];
    for (final child in root.children) {
      _flattenNode(child, result);
    }
    return result;
  }

  void _flattenNode(_FileTreeNode node, List<_FileTreeNode> result) {
    result.add(node);
    // 展开键直接用节点真实路径，省去每次构建的展示路径拼接
    if (node.isDirectory && _expandedDirs.contains(node.path)) {
      for (final child in node.children) {
        _flattenNode(child, result);
      }
    }
  }

  // ─── UI 构建 ───

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nodes = _flattenTree();
    // 展示基准深度：折叠后顶层节点绝对深度可能大于 0，行内换算相对深度
    final baseDepth = nodes.isEmpty ? 0 : nodes.first.depth;
    return CupertinoScrollbar(
      controller: _scrollController,
      child: ListView.builder(
        controller: _scrollController,
        itemCount: nodes.length,
        itemBuilder: (context, index) {
          final node = nodes[index];
          final item = node.isDirectory ? _buildDirItem(node, baseDepth) : _buildFileItem(node, baseDepth);
          return KeyedSubtree(key: ValueKey(node.path), child: item);
        },
      ),
    );
  }

  /// 目录项（始终两行：名称行 + 统计行）
  ///
  /// 选择模式下：选项框独立点击切换全选/全不选，其余区域点击展开/折叠。
  /// 纯展示模式下：整个行区域点击均展开/折叠。
  Widget _buildDirItem(_FileTreeNode node, int baseDepth) {
    final primaryColor = CupertinoTheme.of(context).primaryColor;
    final labelColor = CupertinoColors.label.resolveFrom(context);
    final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(context);
    final depth = node.depth - baseDepth;
    final isExpanded = _expandedDirs.contains(node.path);
    final fileCount = node.fileCount;
    final totalSz = node.totalSize;
    final baseIndent = 12 + depth * 12.0;

    // 选择模式下：选项框三态（直接读节点聚合缓存）
    Widget? trailing;
    if (widget.selectionEnabled) {
      final selectedCount = node.selectedCount;
      final allSelected = selectedCount == fileCount;
      final someSelected = selectedCount > 0 && selectedCount < fileCount;

      trailing = GestureDetector(
        onTap: () {
          _setSubtreeSelected(node, !allSelected);
          _updateSelection();
        },
        child: Icon(
          allSelected
              ? CupertinoIcons.check_mark_circled
              : someSelected
              ? CupertinoIcons.minus_circle
              : CupertinoIcons.circle,
          size: 20,
          color: allSelected || someSelected ? primaryColor : secondaryLabelColor,
        ),
      );
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredPaths.add(node.path)),
      onExit: (_) => setState(() {
        _hoveredPaths.remove(node.path);
        _pressedPaths.remove(node.path);
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressedPaths.add(node.path)),
        onTapCancel: () => setState(() => _pressedPaths.remove(node.path)),
        onTap: () {
          setState(() => _pressedPaths.remove(node.path));
          _toggleDir(node.path);
        },
        child: Container(
          color: _pressedPaths.contains(node.path)
              ? CupertinoColors.systemGrey4.resolveFrom(context)
              : _hoveredPaths.contains(node.path)
              ? CupertinoColors.systemGrey5.resolveFrom(context)
              : null,
          padding: EdgeInsets.only(left: baseIndent, right: 12, top: 6, bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 目录图标 + 子项数量角标
              SizedBox(
                width: 24,
                height: 24,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      isExpanded ? CupertinoIcons.folder_open : CupertinoIcons.folder,
                      size: 24,
                      color: primaryColor,
                    ),
                    if (node.selectedCount > 0)
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                          decoration: BoxDecoration(color: primaryColor, borderRadius: BorderRadius.circular(4)),
                          child: Text(
                            '${node.selectedCount}',
                            style: const TextStyle(
                              fontSize: 7,
                              fontWeight: FontWeight.w600,
                              color: CupertinoColors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: labelColor),
                    ),
                    const SizedBox(height: 2),
                    Text(FormatUtil.size(totalSz), style: TextStyle(fontSize: 11, color: secondaryLabelColor)),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }

  /// 文件项
  Widget _buildFileItem(_FileTreeNode node, int baseDepth) {
    final primaryColor = CupertinoTheme.of(context).primaryColor;
    final labelColor = CupertinoColors.label.resolveFrom(context);
    final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(context);
    final depth = node.depth - baseDepth;
    final isSelected = _selectedNodes.contains(node);

    // 选择模式下：整行可点击切换选中
    final onTap = widget.selectionEnabled && node.fileIndex != null ? () => _toggleFile(node) : null;

    // 选择模式下：行尾勾选框
    Widget? trailing;
    if (widget.selectionEnabled) {
      trailing = GestureDetector(
        onTap: node.fileIndex != null ? () => _toggleFile(node) : null,
        child: Icon(
          isSelected ? CupertinoIcons.check_mark_circled : CupertinoIcons.circle,
          size: 20,
          color: isSelected ? primaryColor : secondaryLabelColor,
        ),
      );
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredPaths.add(node.path)),
      onExit: (_) => setState(() {
        _hoveredPaths.remove(node.path);
        _pressedPaths.remove(node.path);
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressedPaths.add(node.path)),
        onTapCancel: () => setState(() => _pressedPaths.remove(node.path)),
        onTap: () {
          setState(() => _pressedPaths.remove(node.path));
          onTap?.call();
        },
        child: Container(
          color: _pressedPaths.contains(node.path)
              ? CupertinoColors.systemGrey4.resolveFrom(context)
              : _hoveredPaths.contains(node.path)
              ? CupertinoColors.systemGrey5.resolveFrom(context)
              : null,
          padding: EdgeInsets.only(left: 12 + depth * 12.0, right: 12, top: 6, bottom: 6),
          child: Row(
            children: [
              // 文件类型图标（按类型着色，略大于目录图标）
              Icon(
                FileUtil.getFileIcon(node.name),
                size: 24,
                color: FileUtil.getFileIconColor(node.name) ?? secondaryLabelColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: labelColor),
                    ),
                    const SizedBox(height: 2),
                    Text(FormatUtil.size(node.fileSize), style: TextStyle(fontSize: 11, color: secondaryLabelColor)),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class FileUtil {
  /// 获取文件名的小写后缀（不含点），无后缀返回空串
  static String getExtension(String fileName) {
    final ext = p.extension(fileName);
    return ext.isEmpty ? '' : ext.substring(1).toLowerCase();
  }

  /// 根据文件扩展名获取对应的图标
  static IconData getFileIcon(String fileName) {
    final ext = getExtension(fileName);
    return switch (ext) {
      'jpg' || 'jpeg' || 'png' || 'gif' || 'webp' || 'bmp' || 'svg' => CupertinoIcons.photo,
      'mp4' || 'avi' || 'mkv' || 'mov' || 'wmv' || 'flv' || 'webm' => CupertinoIcons.video_camera,
      'mp3' || 'wav' || 'flac' || 'aac' || 'ogg' || 'm4a' => CupertinoIcons.music_note,
      'pdf' => CupertinoIcons.doc_richtext,
      'txt' || 'md' || 'log' || 'nfo' => CupertinoIcons.doc_text,
      'zip' || 'rar' || '7z' || 'tar' || 'gz' || 'bz2' => CupertinoIcons.archivebox,
      'doc' || 'docx' => CupertinoIcons.doc_text,
      'xls' || 'xlsx' || 'csv' => CupertinoIcons.table,
      'torrent' => CupertinoIcons.cloud_download,
      _ => CupertinoIcons.doc,
    };
  }

  /// 根据文件扩展名获取图标着色（按类型区分，默认色返回 null）
  static Color? getFileIconColor(String fileName) {
    final ext = getExtension(fileName);
    return switch (ext) {
      'jpg' || 'jpeg' || 'png' || 'gif' || 'webp' || 'bmp' || 'svg' => CupertinoColors.systemGreen,
      'mp4' || 'avi' || 'mkv' || 'mov' || 'wmv' || 'flv' || 'webm' => CupertinoColors.systemRed,
      'mp3' || 'wav' || 'flac' || 'aac' || 'ogg' || 'm4a' => CupertinoColors.systemPurple,
      'pdf' => CupertinoColors.systemRed,
      'zip' || 'rar' || '7z' || 'tar' || 'gz' || 'bz2' => CupertinoColors.systemOrange,
      _ => null,
    };
  }
}
