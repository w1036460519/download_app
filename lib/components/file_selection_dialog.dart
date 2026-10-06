import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../download_task.dart';
import '../engine/magnet/magnet_task_handler.dart';
import '../utils/responsive_layout.dart';

/// 树节点（文件或目录）
class _TreeNode {
  /// 节点名称（文件名或目录名）
  final String name;

  /// 完整路径（仅文件节点有值）
  final String? fullPath;

  /// 真实 torrent 文件索引（仅文件节点有值）
  final int? fileIndex;

  /// 文件大小（仅文件节点有值）
  final int? fileSize;

  /// 子节点
  final List<_TreeNode> children;

  /// 是否为目录
  bool get isDirectory => children.isNotEmpty;

  /// 目录下的文件总数（递归）
  int get fileCount {
    if (!isDirectory) return 1;
    return children.fold(0, (sum, c) => sum + c.fileCount);
  }

  /// 目录下选中文件总数（递归）
  int selectedCount(Set<int> selected) {
    if (!isDirectory) return selected.contains(fileIndex) ? 1 : 0;
    return children.fold(0, (sum, c) => sum + c.selectedCount(selected));
  }

  /// 目录下文件总大小（递归）
  int get totalSize {
    if (!isDirectory) return fileSize ?? 0;
    return children.fold(0, (sum, c) => sum + c.totalSize);
  }

  /// 目录下选中文件总大小（递归）
  int selectedSize(Set<int> selected) {
    if (!isDirectory) {
      return selected.contains(fileIndex) ? (fileSize ?? 0) : 0;
    }
    return children.fold(0, (sum, c) => sum + c.selectedSize(selected));
  }

  /// 收集所有文件索引（递归）
  void collectFileIndexes(List<int> result) {
    if (!isDirectory) {
      if (fileIndex != null) result.add(fileIndex!);
      return;
    }
    for (final child in children) {
      child.collectFileIndexes(result);
    }
  }

  /// 全选 / 全不选（递归）
  void toggleAll(Set<int> selected, bool select) {
    if (!isDirectory) {
      if (fileIndex != null) {
        if (select) {
          selected.add(fileIndex!);
        } else {
          selected.remove(fileIndex!);
        }
      }
      return;
    }
    for (final child in children) {
      child.toggleAll(selected, select);
    }
  }

  _TreeNode({
    required this.name,
    this.fullPath,
    this.fileIndex,
    this.fileSize,
    List<_TreeNode>? children,
  }) : children = children ?? <_TreeNode>[];
}

/// 扁平化树节点（用于 ListView 展示）
class _FlatNode {
  final _TreeNode node;
  final int depth;

  /// 节点完整路径（用于展开状态追踪）
  final String path;

  const _FlatNode(this.node, this.depth, this.path);
}

/// 文件选择对话框
///
/// 用于 Torrent 文件和磁力链接的文件选择。
/// 支持两种模式：
/// 1. 预加载模式：传入 [files] 直接展示文件列表
/// 2. 轮询模式：传入 [task]，对话框内部定时轮询文件列表（用于元数据未就绪的磁力链接）
///
/// 行为：
/// - loading 态显示加载指示器，每 2 秒轮询一次文件列表
/// - 文件就绪后以树状列表展示（根目录为标题，第二级起展示）
/// - 默认全部展开，支持折叠/展开目录
/// - 取消返回 null，任务保持暂停
///
/// 返回值：`List<int>` 选中的文件索引列表（真实 torrent 文件索引）；null = 取消
class FileSelectionDialog extends StatefulWidget {
  /// 任务对象（轮询模式必需；预加载模式可空）
  final DownloadTask? task;

  /// 对话框标题（预加载模式下 [task] 为空时使用）
  final String? title;

  /// 预加载的文件列表（可选，非空时跳过 loading 直接进入文件列表）
  final List<Map<String, dynamic>>? files;

  const FileSelectionDialog({super.key, this.task, this.title, this.files});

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

  /// 文件列表（null = 尚未加载）
  List<Map<String, dynamic>>? _files;

  /// 树根节点（从第二级开始）
  _TreeNode? _treeRoot;

  /// 根目录名称（用于标题展示）
  String _rootDirName = '';

  /// 选中的文件索引集合（真实 torrent 索引）
  final Set<int> _selectedIndexes = {};

  /// 展开的目录路径集合
  final Set<String> _expandedDirs = {};

  /// 轮询定时器
  Timer? _pollTimer;

  /// 是否正在加载
  bool get _isLoading => _files == null;

  @override
  void initState() {
    super.initState();
    if (widget.files != null && widget.files!.isNotEmpty) {
      _files = widget.files;
      _buildTree();
      _selectAll();
    } else {
      _pollForFiles();
      _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        _pollForFiles();
      });
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  /// 从文件路径构建树结构
  void _buildTree() {
    final files = _files!;
    if (files.isEmpty) return;

    // 提取根目录名称（所有文件路径的第一级目录）
    final firstPath = files.first['path'] as String? ?? '';
    final rootName = firstPath.contains('/')
        ? firstPath.split('/').first
        : firstPath;
    _rootDirName = rootName;

    // 构建从第二级开始的树
    final root = _TreeNode(name: rootName);
    for (final file in files) {
      final path = file['path'] as String? ?? '';
      final parts = path.split('/');
      // 跳过根目录（第一级），从第二级开始构建
      final subParts = parts.length > 1 ? parts.sublist(1) : parts;
      _insertIntoTree(root, subParts, file);
    }

    _treeRoot = root;
    // 排序：目录在前，文件在后，同级按名称排序
    _sortTree(root);
    // 目录默认折叠（不展开）
  }

  /// 递归排序：目录在前、文件在后，同级按名称字母序
  void _sortTree(_TreeNode node) {
    if (!node.isDirectory) return;
    node.children.sort((a, b) {
      if (a.isDirectory != b.isDirectory) {
        return a.isDirectory ? -1 : 1; // 目录在前
      }
      return a.name.compareTo(b.name); // 同名类型按名称排序
    });
    for (final child in node.children) {
      _sortTree(child);
    }
  }

  /// 将文件插入树中
  void _insertIntoTree(
    _TreeNode root,
    List<String> pathParts,
    Map<String, dynamic> file,
  ) {
    _TreeNode current = root;
    String currentPath = '';

    for (int i = 0; i < pathParts.length; i++) {
      final part = pathParts[i];
      currentPath = currentPath.isEmpty ? part : '$currentPath/$part';
      final isLast = i == pathParts.length - 1;

      if (isLast) {
        // 文件节点
        current.children.add(
          _TreeNode(
            name: part,
            fullPath: file['path'] as String?,
            fileIndex: file['index'] as int?,
            fileSize: file['size'] as int?,
          ),
        );
      } else {
        // 目录节点：查找或创建
        _TreeNode? existing;
        for (final child in current.children) {
          if (child.name == part && child.isDirectory) {
            existing = child;
            break;
          }
        }
        if (existing == null) {
          existing = _TreeNode(name: part);
          current.children.add(existing);
        }
        current = existing;
      }
    }
  }

  /// 全选
  void _selectAll() {
    _selectedIndexes.clear();
    final root = _treeRoot;
    if (root != null) {
      for (final child in root.children) {
        child.toggleAll(_selectedIndexes, true);
      }
    }
  }

  /// 轮询获取文件列表
  Future<void> _pollForFiles() async {
    if (!mounted) return;
    final task = widget.task;
    if (task == null) return;
    final files = await MagnetTaskHandler.instance.getTorrentInfo(task);
    if (!mounted) return;
    if (files.isNotEmpty) {
      _pollTimer?.cancel();
      setState(() {
        _files = files;
        _buildTree();
        _selectAll();
      });
    }
  }

  /// 切换文件选中状态
  void _toggleFile(int index) {
    setState(() {
      if (_selectedIndexes.contains(index)) {
        _selectedIndexes.remove(index);
      } else {
        _selectedIndexes.add(index);
      }
    });
  }

  /// 全选 / 全不选
  void _toggleAll() {
    setState(() {
      final root = _treeRoot;
      if (root == null) return;
      final totalFiles = root.children.fold(0, (sum, c) => sum + c.fileCount);
      final allSelected = _selectedIndexes.length == totalFiles;
      for (final child in root.children) {
        child.toggleAll(_selectedIndexes, !allSelected);
      }
    });
  }

  /// 检查是否存在指定类型的文件
  bool _hasFileType(Set<String> extensions) {
    final root = _treeRoot;
    if (root == null) return false;
    return _checkFileType(root, extensions);
  }

  bool _checkFileType(_TreeNode node, Set<String> extensions) {
    if (!node.isDirectory) {
      final ext = node.name.contains('.')
          ? node.name.split('.').last.toLowerCase()
          : '';
      return extensions.contains(ext);
    }
    return node.children.any((c) => _checkFileType(c, extensions));
  }

  /// 仅选中指定类型的文件
  void _selectByType(Set<String> extensions) {
    setState(() {
      _selectedIndexes.clear();
      _collectByType(_treeRoot!, extensions);
    });
  }

  void _collectByType(_TreeNode node, Set<String> extensions) {
    if (!node.isDirectory) {
      final ext = node.name.contains('.')
          ? node.name.split('.').last.toLowerCase()
          : '';
      if (extensions.contains(ext) && node.fileIndex != null) {
        _selectedIndexes.add(node.fileIndex!);
      }
      return;
    }
    for (final child in node.children) {
      _collectByType(child, extensions);
    }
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

  /// 确认下载
  void _confirm() {
    _pollTimer?.cancel();
    final result = _selectedIndexes.toList()..sort();
    Navigator.of(context).pop(result);
  }

  /// 取消选择
  void _cancel() {
    _pollTimer?.cancel();
    Navigator.of(context).pop(null);
  }

  /// 格式化文件大小
  String _formatSize(int bytes) {
    const kb = 1024;
    const mb = 1024 * 1024;
    const gb = 1024 * 1024 * 1024;
    if (bytes < 0) return '--';
    if (bytes < kb) return '$bytes B';
    if (bytes < mb) return '${(bytes / kb).toStringAsFixed(1)} KB';
    if (bytes < gb) return '${(bytes / mb).toStringAsFixed(1)} MB';
    return '${(bytes / gb).toStringAsFixed(1)} GB';
  }

  /// 根据文件扩展名获取对应图标
  IconData _getFileIcon(String fileName) {
    final ext = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : '';
    return switch (ext) {
      'jpg' ||
      'jpeg' ||
      'png' ||
      'gif' ||
      'webp' ||
      'bmp' ||
      'svg' => Icons.photo,
      'mp4' ||
      'avi' ||
      'mkv' ||
      'mov' ||
      'wmv' ||
      'flv' ||
      'webm' => Icons.smart_display,
      'mp3' || 'wav' || 'flac' || 'aac' || 'ogg' || 'm4a' => Icons.audio_file,
      'pdf' => Icons.picture_as_pdf,
      'txt' || 'md' || 'log' || 'nfo' => Icons.description,
      'zip' || 'rar' || '7z' || 'tar' || 'gz' || 'bz2' => Icons.folder_zip,
      'doc' || 'docx' => Icons.description,
      'xls' || 'xlsx' || 'csv' => Icons.table_chart,
      'torrent' => Icons.download,
      _ => Icons.insert_drive_file,
    };
  }

  /// 根据文件扩展名获取图标着色（按类型区分，默认色返回 null）
  Color? _getFileIconColor(String fileName) {
    final ext = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : '';
    return switch (ext) {
      'jpg' ||
      'jpeg' ||
      'png' ||
      'gif' ||
      'webp' ||
      'bmp' ||
      'svg' => Colors.green,
      'mp4' ||
      'avi' ||
      'mkv' ||
      'mov' ||
      'wmv' ||
      'flv' ||
      'webm' => Colors.redAccent,
      'mp3' || 'wav' || 'flac' || 'aac' || 'ogg' || 'm4a' => Colors.purple,
      'pdf' => Colors.red,
      'zip' || 'rar' || '7z' || 'tar' || 'gz' || 'bz2' => Colors.orange,
      _ => null,
    };
  }

  /// 扁平化树为列表（仅包含展开的节点）
  List<_FlatNode> _flattenTree() {
    final root = _treeRoot;
    if (root == null) return [];
    final result = <_FlatNode>[];
    for (final child in root.children) {
      _flattenNode(child, 0, '', result);
    }
    return result;
  }

  void _flattenNode(
    _TreeNode node,
    int depth,
    String parentPath,
    List<_FlatNode> result,
  ) {
    final currentPath = parentPath.isEmpty
        ? node.name
        : '$parentPath/${node.name}';
    result.add(_FlatNode(node, depth, currentPath));

    if (node.isDirectory && _expandedDirs.contains(currentPath)) {
      for (final child in node.children) {
        _flattenNode(child, depth + 1, currentPath, result);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDesktop = ResponsiveValue.isDesktop(context);

    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Column(
          children: [
            Text(
              _rootDirName.isNotEmpty
                  ? _rootDirName
                  : widget.task?.name ?? widget.title ?? '选择下载文件',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16),
            ),
          ],
        ),
        content: SizedBox(
          width: isDesktop ? 560 : double.maxFinite,
          child: _isLoading
              ? _buildLoading(colorScheme)
              : _buildFileList(colorScheme),
        ),
        actions: [
          TextButton(onPressed: _cancel, child: const Text('取消')),
          FilledButton(
            onPressed: _isLoading ? null : _confirm,
            child: Text(
              _isLoading ? '加载中...' : '下载 (${_selectedIndexes.length})',
            ),
          ),
        ],
      ),
    );
  }

  /// 加载态视图
  Widget _buildLoading(ColorScheme colorScheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 24),
        CircularProgressIndicator(color: colorScheme.primary),
        const SizedBox(height: 16),
        Text(
          '正在获取文件列表...',
          style: TextStyle(fontSize: 14, color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  /// 文件列表视图（树状）
  Widget _buildFileList(ColorScheme colorScheme) {
    final root = _treeRoot;
    if (root == null) return const SizedBox.shrink();

    final totalSelectedSize = root.children.fold(
      0,
      (sum, c) => sum + c.selectedSize(_selectedIndexes),
    );

    final flatNodes = _flattenTree();
    final isDesktop = ResponsiveValue.isDesktop(context);

    final hasVideo = _hasFileType(_videoExts);
    final hasAudio = _hasFileType(_audioExts);
    final hasImage = _hasFileType(_imageExts);
    final hasQuickOptions = hasVideo || hasAudio || hasImage;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        // 文件树列表
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: isDesktop
                ? MediaQuery.of(context).size.height * 0.5
                : MediaQuery.of(context).size.height * 0.4,
          ),
          child: ListView.builder(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: flatNodes.length,
            itemBuilder: (context, index) {
              final flat = flatNodes[index];
              if (flat.node.isDirectory) {
                return _buildDirItem(flat, colorScheme);
              } else {
                return _buildFileItem(flat, colorScheme);
              }
            },
          ),
        ),
        const SizedBox(height: 8),
        // 分割线
        const Divider(height: 1),
        const SizedBox(height: 8),
        // 底部操作栏：根据宽度自适应单行/双行
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // 估算右侧内容宽度：快捷选项 + 全选 ≈ 200px
              const rightContentWidth = 200.0;
              final isWideEnough =
                  constraints.maxWidth > rightContentWidth + 100;

              return isWideEnough
                  ? _buildSingleRow(
                      colorScheme,
                      totalSelectedSize,
                      hasQuickOptions,
                    )
                  : _buildTwoRows(
                      colorScheme,
                      totalSelectedSize,
                      hasQuickOptions,
                    );
            },
          ),
        ),
      ],
    );
  }

  /// 单行布局：已选（左）| 快捷选项 + 全选（右）
  Widget _buildSingleRow(
    ColorScheme colorScheme,
    int totalSelectedSize,
    bool hasQuickOptions,
  ) {
    return Row(
      children: [
        // 已选统计（靠左）
        Text(
          '已选: ${_selectedIndexes.length} | ${_formatSize(totalSelectedSize)}',
          style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
        ),
        const Spacer(),
        // 快捷选项 + 全选（靠右）
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasQuickOptions) ...[
              _buildQuickOptions(colorScheme),
              const SizedBox(width: 12),
            ],
            _buildSelectAll(colorScheme),
          ],
        ),
      ],
    );
  }

  /// 双行布局：第一行已选（左），第二行快捷选项 + 全选（右）
  Widget _buildTwoRows(
    ColorScheme colorScheme,
    int totalSelectedSize,
    bool hasQuickOptions,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 第一行：已选统计（靠左）
        Text(
          '已选: ${_selectedIndexes.length} | ${_formatSize(totalSelectedSize)}',
          style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        // 第二行：快捷选项 + 全选（靠右）
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (hasQuickOptions) ...[
              _buildQuickOptions(colorScheme),
              const SizedBox(width: 12),
            ],
            _buildSelectAll(colorScheme),
          ],
        ),
      ],
    );
  }

  /// 快捷选项组
  Widget _buildQuickOptions(ColorScheme colorScheme) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_hasFileType(_videoExts))
          _buildQuickOption(
            icon: Icons.smart_display,
            label: '视频',
            color: colorScheme.primary,
            onTap: () => _selectByType(_videoExts),
            colorScheme: colorScheme,
          ),
        if (_hasFileType(_videoExts) &&
            (_hasFileType(_audioExts) || _hasFileType(_imageExts)))
          const SizedBox(width: 6),
        if (_hasFileType(_audioExts))
          _buildQuickOption(
            icon: Icons.audio_file,
            label: '音乐',
            color: Colors.purple,
            onTap: () => _selectByType(_audioExts),
            colorScheme: colorScheme,
          ),
        if (_hasFileType(_audioExts) && _hasFileType(_imageExts))
          const SizedBox(width: 6),
        if (_hasFileType(_imageExts))
          _buildQuickOption(
            icon: Icons.photo,
            label: '图片',
            color: Colors.green,
            onTap: () => _selectByType(_imageExts),
            colorScheme: colorScheme,
          ),
      ],
    );
  }

  /// 全选按钮
  Widget _buildSelectAll(ColorScheme colorScheme) {
    final totalFiles = _treeRoot!.children.fold(
      0,
      (sum, c) => sum + c.fileCount,
    );
    final allSelected = _selectedIndexes.length == totalFiles;
    final someSelected =
        _selectedIndexes.isNotEmpty && _selectedIndexes.length < totalFiles;

    return InkWell(
      onTap: _toggleAll,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '全选',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              allSelected
                  ? Icons.check_circle
                  : someSelected
                  ? Icons.indeterminate_check_box
                  : Icons.radio_button_unchecked,
              size: 20,
              color: allSelected || someSelected
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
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
    required ColorScheme colorScheme,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: color,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 目录项（始终两行：名称行 + 统计行）
  ///
  /// 选项框独立点击切换全选/全不选，其余区域点击展开/折叠
  Widget _buildDirItem(_FlatNode flat, ColorScheme colorScheme) {
    final node = flat.node;
    final currentPath = flat.path;
    final depth = flat.depth;
    final isExpanded = _expandedDirs.contains(currentPath);
    final fileCount = node.fileCount;
    final selectedCount = node.selectedCount(_selectedIndexes);
    final allSelected = selectedCount == fileCount;
    final someSelected = selectedCount > 0 && selectedCount < fileCount;
    final totalSz = node.totalSize;
    final baseIndent = 12 + depth * 14.0;

    /// 切换该目录下所有文件的选中状态
    void toggleDirSelection() {
      setState(() {
        final select = !allSelected;
        node.toggleAll(_selectedIndexes, select);
      });
    }

    return InkWell(
      onTap: () => _toggleDir(currentPath),
      child: Container(
        padding: EdgeInsets.only(
          left: baseIndent,
          right: 12,
          top: 6,
          bottom: 6,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // 目录图标（与文件图标同样大小，垂直居中）
            Icon(
              isExpanded ? Icons.folder_open : Icons.folder,
              size: 24,
              color: colorScheme.primary,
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
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$fileCount | ${_formatSize(totalSz)}',
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            // 选项框（独立点击区域，切换全选/全不选）
            GestureDetector(
              onTap: toggleDirSelection,
              child: Icon(
                allSelected
                    ? Icons.check_circle
                    : someSelected
                    ? Icons.indeterminate_check_box
                    : Icons.radio_button_unchecked,
                size: 20,
                color: allSelected || someSelected
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 文件项
  Widget _buildFileItem(_FlatNode flat, ColorScheme colorScheme) {
    final node = flat.node;
    final depth = flat.depth;
    final isSelected = _selectedIndexes.contains(node.fileIndex);

    return InkWell(
      onTap: () {
        if (node.fileIndex != null) {
          _toggleFile(node.fileIndex!);
        }
      },
      child: Container(
        padding: EdgeInsets.only(
          left: 12 + depth * 14.0 + 24, // +24 对齐目录项的图标区域
          right: 12,
          top: 6,
          bottom: 6,
        ),
        child: Row(
          children: [
            // 文件类型图标（按类型着色，略大于目录图标）
            Icon(
              _getFileIcon(node.name),
              size: 24,
              color:
                  _getFileIconColor(node.name) ?? colorScheme.onSurfaceVariant,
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
                    style: TextStyle(
                      fontSize: 13,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _formatSize(node.fileSize ?? 0),
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            // 选中状态（独立点击区域，置于行尾）
            GestureDetector(
              onTap: node.fileIndex != null
                  ? () => _toggleFile(node.fileIndex!)
                  : null,
              child: Icon(
                isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 20,
                color: isSelected
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
