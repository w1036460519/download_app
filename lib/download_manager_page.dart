import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'components/animations.dart';
import 'components/common/colors.dart';
import 'components/common/sizes.dart';
import 'components/common/text_styles.dart';
import 'components/file_selection_dialog.dart';
import 'components/task_status_style.dart';
import 'download_task.dart';
import 'engine/download_task_handler.dart';
import 'log_manager.dart';
import 'settings_manager.dart';
import 'settings_page.dart';
import 'task_detail_page.dart';
import 'task_manager.dart';
import 'task_status.dart';
import 'utils/format_util.dart';
import 'utils/nickname_util.dart';
import 'utils/responsive_layout.dart';
import 'utils/video_util.dart';
import 'video_player_page.dart';

/// 导航区块：下载 / 播放 / 设置
enum _NavSection { download, playback, settings }

/// 下载管理器主页
///
/// 采用两段式自适应导航：
/// - 窄屏（< 600）：底部 NavigationBar
/// - 宽屏（>= 600）：常驻 NavigationDrawer（头像 + 昵称 + 导航项）
class DownloadManagerPage extends StatefulWidget {
  const DownloadManagerPage({super.key});

  @override
  State<DownloadManagerPage> createState() => _DownloadManagerPageState();
}

/// 按钮尺寸常量
class _ButtonStyle {
  static const double fontSize = 14.0;
  static const double padH = 12.0;
  static const double padV = 4.0;
}

class _DownloadManagerPageState extends State<DownloadManagerPage> {
  final DownloadTaskHandler _handler = DownloadTaskHandler.instance;
  final TaskManager _taskManager = TaskManager.instance;
  final TextEditingController _magnetController = TextEditingController();
  final LogManager _logManager = LogManager.instance;

  // 批量删除模式
  bool _isBatchMode = false;
  final Set<String> _selectedTaskIds = {};

  // 监听下载路径变更以触发本地任务扫描
  late String _lastDownloadPath;

  // 当前导航区块
  _NavSection _section = _NavSection.download;

  @override
  void initState() {
    super.initState();
    _taskManager.addListener(_onTaskDataChanged);
    _lastDownloadPath = SettingsManager.instance.effectiveDownloadPath;
    SettingsManager.instance.addListener(_onSettingsChanged);
    // 延迟到首帧后执行，确保 LogManager 已初始化
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initSession();
    });
  }

  void _onSettingsChanged() {
    final currentPath = SettingsManager.instance.effectiveDownloadPath;
    if (currentPath != _lastDownloadPath) {
      _lastDownloadPath = currentPath;
      if (currentPath.isNotEmpty) {
        _handler.scanLocalFile();
      }
    }
  }

  @override
  void dispose() {
    _taskManager.removeListener(_onTaskDataChanged);
    SettingsManager.instance.removeListener(_onSettingsChanged);
    _magnetController.dispose();
    _handler.destroy();
    super.dispose();
  }

  void _onTaskDataChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _log(String message) {
    _logManager.i(message);
  }

  // ========== 导航模型（下载 / 播放 / 设置） ==========

  /// 当前选中的导航索引
  int get _selectedNavIndex => _section.index;

  /// 导航目的地选择：切换当前导航区块
  void _onNavSelected(int index) {
    setState(() => _section = _NavSection.values[index]);
  }

  /// 导航目的地元数据：下载（带下载中徽标）/ 播放 / 设置。
  /// 供 NavigationBar / NavigationDrawer 两种布局共享，消除重复。
  List<({IconData icon, IconData selectedIcon, String label, int badge})>
  _navItems() {
    return [
      (
        icon: Icons.download_outlined,
        selectedIcon: Icons.download,
        label: _sectionLabel(_NavSection.download),
        badge: _taskManager.tasks
            .where((t) => t.taskStatus == TaskStatus.downloading)
            .length,
      ),
      (
        icon: Icons.play_circle_outline,
        selectedIcon: Icons.play_circle,
        label: _sectionLabel(_NavSection.playback),
        badge: 0,
      ),
      (
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings,
        label: _sectionLabel(_NavSection.settings),
        badge: 0,
      ),
    ];
  }

  /// 按元数据构造带徽标的图标（badge<=0 时不显示徽标）。
  Widget _navIcon(IconData icon, int badge, {Color? color}) {
    final w = Icon(icon, color: color);
    return badge > 0 ? Badge(label: Text('$badge'), child: w) : w;
  }

  // ========== 下载统计 ==========

  int get _totalDownloadRate {
    return _taskManager.tasks
        .where((t) => t.isDownloading)
        .fold(0, (sum, t) => sum + (t.downloadRate > 0 ? t.downloadRate : 0));
  }

  String get _remainingTime {
    final rate = _totalDownloadRate;
    if (rate <= 0) return FormatUtil.unknownText;
    final totalRemaining = _taskManager.tasks
        .where((t) => t.isDownloading)
        .fold(0, (sum, t) {
          if (t.totalSize < 0 || t.totalDone < 0) return sum;
          return sum + (t.totalSize - t.totalDone).clamp(0, t.totalSize);
        });
    if (totalRemaining <= 0) return FormatUtil.unknownText;
    return FormatUtil.duration(totalRemaining ~/ rate);
  }

  // ========== 格式化 ==========

  /// 格式化下载进度："已下载 / 总量"，未知时回退 '--'
  static String _formatProgress(int totalDone, int totalSize) {
    final done = FormatUtil.size(totalDone);
    final total = FormatUtil.size(totalSize);
    return '$done / $total';
  }

  // ========== 初始化 ==========

  Future<void> _initSession() async {
    try {
      _log('初始化下载管理器...');
      await _handler.loadTasks();
      // 初始化完成后扫描本地任务（增量添加 + 失效标记）
      await _handler.scanLocalFile();
      _log('下载管理器初始化成功');
    } catch (e, stack) {
      _log('初始化失败: $e');
      _log('堆栈: $stack');
    }
  }

  // ========== 任务操作 ==========

  Future<void> _addFromTorrentFile() async {
    final (canProceed, downloadPath) = await SettingsManager.instance
        .checkAndResolveDownloadPath(context);
    if (!canProceed || downloadPath == null || downloadPath.isEmpty) {
      _log('下载路径未就绪，取消添加');
      return;
    }
    try {
      // 不限文件类型，由 App 侧过滤 .torrent
      final picked = await openFiles();
      if (picked.isEmpty) {
        _log('用户取消选择');
        return;
      }
      _log('选择 ${picked.length} 个条目');

      // 收集 .torrent 文件：文件直接过滤，目录探查一层
      final torrentPaths = <String>[];
      for (final f in picked) {
        final entity = FileSystemEntity.typeSync(f.path);
        if (entity == FileSystemEntityType.file) {
          if (f.path.toLowerCase().endsWith('.torrent')) {
            torrentPaths.add(f.path);
          }
        } else if (entity == FileSystemEntityType.directory) {
          final dir = Directory(f.path);
          for (final sub in dir.listSync(followLinks: false)) {
            if (sub is File && sub.path.toLowerCase().endsWith('.torrent')) {
              torrentPaths.add(sub.path);
            }
          }
        }
      }
      if (torrentPaths.isEmpty) {
        _showError('未找到 .torrent 文件');
        return;
      }
      _log('收集到 ${torrentPaths.length} 个种子文件');

      // 显示加载指示器
      if (!mounted) return;
      _showLoadingIndicator();

      try {
        final handler = DownloadTaskHandler.instance;
        if (torrentPaths.length == 1) {
          // 单文件：解析 → 文件选择弹框 → 携带勾选提交
          final ok = await _addSingleTorrent(
            handler,
            torrentPaths.single,
            downloadPath,
          );
          _log(ok ? '添加成功: 1个任务' : '添加失败');
        } else {
          // 多文件（批量）：逐个解析，默认全选下载
          var added = 0;
          for (final path in torrentPaths) {
            final parsed = await handler.prepareTorrentFile(path);
            if (parsed == null) continue;
            final hash = await handler.addTorrentFiles(
              infoHash: parsed.infoHash,
              torrentFile: path,
            );
            if (hash != null) added++;
          }
          _log('添加成功: $added个任务（${torrentPaths.length}个文件）');
        }
      } finally {
        _hideLoadingIndicator();
      }
    } catch (e, stack) {
      _log('添加失败: $e');
      _log('堆栈: $stack');
    }
  }

  /// 移动端添加任务底部菜单（恢复响应式重构前的 FAB 入口）
  void _showAddTaskSheet() {
    final brightness = Theme.of(context).brightness;
    final iconSize = AppleSizes.body(ScreenType.compact);
    final bodyStyle = AppleTextStyles.body(brightness, ScreenType.compact);
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.link, size: iconSize),
              title: Text('添加链接', style: bodyStyle),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                _showMagnetInputDialog();
              },
            ),
            ListTile(
              leading: Icon(Icons.bluetooth, size: iconSize),
              title: Text('添加 BT（支持多选）', style: bodyStyle),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                _addFromTorrentFile();
              },
            ),
          ],
        ),
      ),
    );
  }

  /// 单个种子文件添加流程：解析 → 勾选文件 → 提交
  ///
  /// 返回是否添加成功；用户取消弹框视为未添加。
  Future<bool> _addSingleTorrent(
    DownloadTaskHandler handler,
    String torrentPath,
    String downloadPath,
  ) async {
    final parsed = await handler.prepareTorrentFile(torrentPath);
    if (parsed == null) {
      _showError('解析种子文件失败');
      return false;
    }
    if (!mounted) return false;

    final selected = await showDialog<List<int>>(
      context: context,
      builder: (_) => FileSelectionDialog(
        title: p.basename(torrentPath),
        files: DownloadTaskHandler.filesToDialogMaps(parsed.files),
      ),
    );
    if (selected == null) {
      _log('用户取消文件选择');
      return false;
    }
    // 空列表 = 全选语义（与 wrapper 空选择一致）
    final hash = await handler.addTorrentFiles(
      infoHash: parsed.infoHash,
      torrentFile: torrentPath,
      fileIndexes: selected.isEmpty ? null : selected,
    );
    return hash != null;
  }

  /// 显示加载指示器（不可点击背景关闭）
  void _showLoadingIndicator() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          ),
        ),
      ),
    );
  }

  /// 关闭加载指示器
  void _hideLoadingIndicator() {
    if (mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  /// 显示错误提示 SnackBar
  void _showError(String message) {
    if (!mounted) return;
    final brightness = Theme.of(context).brightness;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppleColors.tertiarySystemGroupedBackground(
          brightness,
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// 正则：匹配 40 位十六进制 info hash（SHA-1）
  static final _infoHashPattern = RegExp(r'^[0-9a-fA-F]{40}$');

  Future<void> _addFromMagnet({String? uri}) async {
    final raw = uri ?? _magnetController.text;
    // 逐行处理：裸 info hash 自动构造 magnet 链接
    final lines = raw
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty);
    final links = <String>[];
    for (final line in lines) {
      if (_infoHashPattern.hasMatch(line)) {
        links.add('magnet:?xt=urn:btih:$line');
      } else {
        links.add(line);
      }
    }
    if (links.isEmpty) {
      _showError('链接为空');
      return;
    }
    _showLoadingIndicator();
    try {
      _log('添加链接: ${links.length}个');
      final infoHashes = await _handler.addLinkTasks(links);
      if (infoHashes.isEmpty) {
        _showError('添加失败');
        return;
      }
      _log('添加成功: ${infoHashes.length}个任务');
      _magnetController.clear();
    } catch (e, stack) {
      _log('添加失败: $e');
      _log('堆栈: $stack');
      _showError('添加异常: $e');
    } finally {
      _hideLoadingIndicator();
    }
  }

  void _showMagnetInputDialog() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加链接'),
        content: TextField(
          controller: _magnetController,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: 'magnet / http 链接或 info hash，每行一个',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _magnetController.clear();
            },
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              _addFromMagnet(uri: _magnetController.text);
            },
            child: const Text('添加'),
          ),
        ],
      ),
    );
  }

  void _togglePause(DownloadTask task) async {
    _log('切换任务状态: $task');
    String? error;
    if (task.isPaused) {
      error = await _handler.resumeTask(task);
    } else {
      error = await _handler.pauseTask(task);
    }
    if (error != null) _showError(error);
  }

  /// 删除确认对话框（支持单个 / 批量）
  void _showDeleteDialog(List<DownloadTask> tasks) {
    bool deleteFiles = false;
    final count = tasks.length;
    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final brightness = Theme.of(dialogCtx).brightness;
        final screenType = ScreenBreakpoints.typeOf(
          MediaQuery.of(dialogCtx).size.width,
        );
        final bodyStyle = AppleTextStyles.body(brightness, screenType);
        final colorScheme = Theme.of(dialogCtx).colorScheme;
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) => AlertDialog(
            title: Text('删除任务'),
            content: InkWell(
              onTap: () => setDialogState(() => deleteFiles = !deleteFiles),
              child: Row(
                children: [
                  Checkbox(
                    value: deleteFiles,
                    onChanged: (v) =>
                        setDialogState(() => deleteFiles = v ?? false),
                  ),
                  const SizedBox(width: 4),
                  Text('删除本地文件', style: bodyStyle),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  if (_isBatchMode) _exitBatchMode();
                },
                child: Text('取消', style: bodyStyle),
              ),
              TextButton(
                onPressed: () async {
                  Navigator.pop(context);
                  for (final task in tasks) {
                    await _handler.deleteTask(task, deleteFiles: deleteFiles);
                    _log('移除: ${task.displayName}');
                  }
                  if (_isBatchMode) _exitBatchMode();
                },
                style: TextButton.styleFrom(foregroundColor: colorScheme.error),
                child: Text(count > 1 ? '删除 ($count)' : '删除', style: bodyStyle),
              ),
            ],
          ),
        );
      },
    );
  }

  // ========== 批量操作 ==========

  void _enterBatchMode(String initialTaskId) {
    setState(() {
      _isBatchMode = true;
      _selectedTaskIds.clear();
      _selectedTaskIds.add(initialTaskId);
    });
  }

  void _toggleTaskSelection(String taskId) {
    setState(() {
      if (_selectedTaskIds.contains(taskId)) {
        _selectedTaskIds.remove(taskId);
      } else {
        _selectedTaskIds.add(taskId);
      }
    });
  }

  void _exitBatchMode() {
    setState(() {
      _isBatchMode = false;
      _selectedTaskIds.clear();
    });
  }

  void _showBatchDeleteDialog() {
    final selectedTasks = _taskManager.tasks
        .where((t) => _selectedTaskIds.contains(t.taskId))
        .toList();
    _showDeleteDialog(selectedTasks);
  }

  // ========== 构建 ==========

  @override
  Widget build(BuildContext context) {
    // Material 三段式自适应导航，窗口尺寸变化时按 ScreenType 动态切换：
    // compact 底部 NavigationBar / medium 紧凑 Rail（图标+文字）
    // / expanded 自绘展开侧栏（M3 2024 expanded rail 规格，整行胶囊）。
    return Theme(
      data: Theme.of(context),
      child: ResponsiveBuilder(
        builder: (context, screenType) {
          return switch (screenType) {
            ScreenType.compact => _buildCompactScaffold(context),
            ScreenType.medium => _buildSidebarScaffold(
              context,
              extended: false,
            ),
            ScreenType.expanded => _buildSidebarScaffold(
              context,
              extended: true,
            ),
          };
        },
      ),
    );
  }

  /// 主内容区按导航区块切换。
  ///
  /// 使用 [IndexedStack] 保持所有区块 State，避免切换时重建。
  /// [compact] 为 true 时设置区块不带标题头（标题由 AppBar 承担）。
  Widget _buildSectionBody(BuildContext context, {required bool compact}) {
    return IndexedStack(
      index: _section.index,
      children: [
        _buildMainContent(context),
        _buildPlaybackPlaceholder(context),
        compact ? const SettingsBody() : _buildSettingsPanel(context),
      ],
    );
  }

  // ========== Compact 布局 (< 600px) ==========

  /// Compact 布局：底部 NavigationBar（下载/播放/设置），无 AppBar
  Widget _buildCompactScaffold(BuildContext context) {
    final items = _navItems();
    return Scaffold(
      // 移动端不显示 AppBar，节省顶部空间
      // 添加任务入口（仅窄屏下载页显示，桌面端在标题行 + 菜单）
      floatingActionButton: _section == _NavSection.download
          ? FloatingActionButton(
              onPressed: _showAddTaskSheet,
              child: const Icon(Icons.add),
            )
          : null,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: _buildSectionBody(context, compact: true)),
            _buildStatusBar(context),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedNavIndex,
        onDestinationSelected: _onNavSelected,
        destinations: [
          for (final item in items)
            NavigationDestination(
              icon: _navIcon(item.icon, item.badge),
              selectedIcon: Icon(item.selectedIcon),
              label: item.label,
            ),
        ],
      ),
    );
  }

  // ========== 侧边栏布局 (>= 600px) ==========

  /// 侧边栏布局：常驻侧栏 + 主内容 + 底部状态栏。
  ///
  /// [extended] 由窗口宽度决定：中等档（600-940）用 NavigationRail
  /// 紧凑排列（图标下带小字）；展开档（>=940）用 NavigationDrawer
  /// 整行胶囊高亮。
  Widget _buildSidebarScaffold(BuildContext context, {required bool extended}) {
    final items = _navItems();
    final brightness = Theme.of(context).brightness;
    final bgColor = AppleColors.groupedBackground(brightness);
    final labelColor = AppleColors.label(brightness);
    final labelStyle = TextStyle(
      color: labelColor,
      fontWeight: FontWeight.w500,
    );
    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: Row(
          children: [
            if (extended)
              NavigationDrawer(
                backgroundColor: bgColor,
                selectedIndex: _selectedNavIndex,
                onDestinationSelected: _onNavSelected,
                indicatorColor: AppleColors.highlight(brightness),
                children: [
                  _buildSidebarHeader(context, extended: true),
                  for (int i = 0; i < items.length; i++)
                    NavigationDrawerDestination(
                      icon: Icon(
                        items[i].icon,
                        color: i == _selectedNavIndex
                            ? Colors.white
                            : labelColor,
                      ),
                      selectedIcon: Icon(
                        items[i].selectedIcon,
                        color: Colors.white,
                      ),
                      label: Text(
                        items[i].badge > 0
                            ? '${items[i].label}  ${items[i].badge}'
                            : items[i].label,
                        style: labelStyle.copyWith(
                          color: i == _selectedNavIndex
                              ? Colors.white
                              : labelColor,
                        ),
                      ),
                    ),
                ],
              )
            else
              NavigationRail(
                backgroundColor: bgColor,
                labelType: NavigationRailLabelType.all,
                selectedIndex: _selectedNavIndex,
                onDestinationSelected: _onNavSelected,
                indicatorColor: AppleColors.highlight(brightness),
                selectedLabelTextStyle: labelStyle,
                unselectedLabelTextStyle: labelStyle,
                leading: _buildSidebarHeader(context, extended: false),
                destinations: [
                  for (int i = 0; i < items.length; i++)
                    NavigationRailDestination(
                      icon: _navIcon(
                        items[i].icon,
                        items[i].badge,
                        color: i == _selectedNavIndex
                            ? Colors.white
                            : labelColor,
                      ),
                      selectedIcon: Icon(
                        items[i].selectedIcon,
                        color: Colors.white,
                      ),
                      label: Text(items[i].label),
                    ),
                ],
              ),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(
              child: Column(
                children: [
                  Expanded(child: _buildSectionBody(context, compact: false)),
                  _buildStatusBar(context),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 侧边栏头部：头像 + 昵称（macOS 顶部留白避让窗口按钮）
  ///
  /// 展开档大头像+昵称；中等档栏宽仅 80，只放小头像。
  Widget _buildSidebarHeader(BuildContext context, {required bool extended}) {
    final theme = Theme.of(context);
    final nickname = SettingsManager.instance.nickname;
    final radius = extended ? 32.0 : 20.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(8, Platform.isMacOS ? 40 : 16, 8, 8),
      child: Column(
        children: [
          FadeSlideIn(
            offset: 12,
            child: BounceIn(
              child: CircleAvatar(
                radius: radius,
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Text(
                  avatarEmojiForNickname(nickname),
                  style: TextStyle(fontSize: radius),
                ),
              ),
            ),
          ),
          if (extended)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                nickname,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }

  // ========== 播放占位页 ==========

  /// 播放占位页（功能开发中）
  Widget _buildPlaybackPlaceholder(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          BounceIn(
            child: Icon(
              Icons.play_circle_outline,
              size: 64,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '播放功能开发中',
            style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 16),
          ),
        ],
      ),
    );
  }

  // ========== 底部状态栏 ==========

  /// 底部状态栏组件
  Widget _buildStatusBar(BuildContext context) {
    // 无下载任务时隐藏
    if (_totalDownloadRate <= 0 && _remainingTime == '--') {
      return const SizedBox.shrink();
    }

    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: colorScheme.outlineVariant, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          // 下载速度
          Icon(
            Icons.arrow_downward,
            size: 14,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
          Text(
            FormatUtil.speed(_totalDownloadRate),
            style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
          ),
          // 分隔符
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Container(
              width: 1,
              height: 12,
              color: colorScheme.outlineVariant,
            ),
          ),
          // 剩余时间
          Icon(Icons.schedule, size: 14, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(
            _remainingTime,
            style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  /// 设置面板（宽屏侧边栏模式）
  ///
  /// 头部展示标题“设置”，内容为通用设置体。
  Widget _buildSettingsPanel(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '设置',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
        ),
        const Expanded(child: SettingsBody()),
      ],
    );
  }

  // ========== 主内容区 ==========

  /// 主内容区
  Widget _buildMainContent(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tasks = _taskManager.tasks;
    final hasSidebar = ResponsiveValue.hasSidebar(context);
    final downloadingCount = _taskManager.tasks
        .where((t) => t.isDownloading)
        .length;
    final totalCount = _taskManager.tasks.length;
    final selectedCount = _selectedTaskIds.length;

    // 选择 / 取消按钮
    final selectBtn = OutlinedButton(
      onPressed: () {
        setState(() {
          _isBatchMode = !_isBatchMode;
          if (!_isBatchMode) _selectedTaskIds.clear();
        });
      },
      style: OutlinedButton.styleFrom(
        foregroundColor: _isBatchMode
            ? colorScheme.error
            : colorScheme.onSurface,
        side: BorderSide(
          color: _isBatchMode ? colorScheme.error : colorScheme.outlineVariant,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: _ButtonStyle.padH,
          vertical: _ButtonStyle.padV,
        ),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(
        _isBatchMode ? '取消' : '选择',
        style: const TextStyle(fontSize: _ButtonStyle.fontSize),
      ),
    );

    // 删除按钮
    final deleteBtn = OutlinedButton(
      onPressed: selectedCount > 0 ? _showBatchDeleteDialog : null,
      style: OutlinedButton.styleFrom(
        foregroundColor: colorScheme.error,
        side: BorderSide(
          color: selectedCount > 0
              ? colorScheme.error
              : colorScheme.outlineVariant,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: _ButtonStyle.padH,
          vertical: _ButtonStyle.padV,
        ),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: const Text(
        '删除',
        style: TextStyle(fontSize: _ButtonStyle.fontSize),
      ),
    );

    return Column(
      children: [
        // 标题行（仅宽屏展示）
        if (hasSidebar)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Text(
                  _sectionLabel(_NavSection.download),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${tasks.length}个任务',
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                // 添加任务（仅下载页显示）
                if (_section == _NavSection.download)
                  PopupMenuButton<String>(
                    position: PopupMenuPosition.under,
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    icon: const Icon(Icons.add, size: 20),
                    tooltip: '添加任务',
                    onSelected: (value) {
                      switch (value) {
                        case 'link':
                          _showMagnetInputDialog();
                        case 'bt':
                          _addFromTorrentFile();
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'link',
                        child: Row(
                          children: [
                            Icon(Icons.link, size: 20),
                            SizedBox(width: 12),
                            Text('添加链接'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'bt',
                        child: Row(
                          children: [
                            Icon(Icons.bluetooth, size: 20),
                            SizedBox(width: 12),
                            Text('添加 BT（支持多选批量）'),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        // 操作按钮行（始终展示，Wrap 自适应防溢出）
        Padding(
          padding: switch (hasSidebar) {
            true => const EdgeInsets.fromLTRB(16, 0, 12, 8),
            false => const EdgeInsets.fromLTRB(12, 8, 12, 6),
          },
          child: Row(
            children: [
              // 左侧按钮组：Wrap 实现自动换行
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    selectBtn,
                    if (_isBatchMode) ...[
                      deleteBtn,
                    ] else ...[
                      // 全部开始
                      _buildOutlinedButton(
                        context,
                        '全部开始',
                        downloadingCount < totalCount
                            ? () async {
                                for (final t in _taskManager.tasks) {
                                  if (t.isPaused) {
                                    await _handler.resumeTask(t);
                                  }
                                }
                              }
                            : null,
                      ),
                      // 全部暂停
                      _buildOutlinedButton(
                        context,
                        '全部暂停',
                        downloadingCount > 0
                            ? () async {
                                for (final t in _taskManager.tasks) {
                                  if (t.isDownloading) {
                                    await _handler.pauseTask(t);
                                  }
                                }
                              }
                            : null,
                      ),
                      // 桌面端展示删除按钮（移动端隐藏）
                      if (hasSidebar) deleteBtn,
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: tasks.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      BounceIn(
                        child: Icon(
                          Icons.cloud_download_outlined,
                          size: 64,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '暂无下载任务',
                        style: TextStyle(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () => _handler.scanLocalFile(),
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    itemCount: tasks.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      return FadeSlideIn(
                        delayMs: index * 60,
                        offset: 16,
                        child: _buildTaskItem(tasks[index]),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  /// 构建边框按钮
  Widget _buildOutlinedButton(
    BuildContext context,
    String label,
    VoidCallback? onPressed,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: colorScheme.onSurface,
        side: BorderSide(color: colorScheme.outlineVariant),
        padding: const EdgeInsets.symmetric(
          horizontal: _ButtonStyle.padH,
          vertical: _ButtonStyle.padV,
        ),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label, style: const TextStyle(fontSize: 14)),
    );
  }

  /// 进入播放页（边下边播）
  void _openPlayer(String taskId, int fileIndex, String title) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            VideoPlayerPage(taskId: taskId, fileIndex: fileIndex, title: title),
      ),
    );
  }

  /// 任务卡片
  ///
  /// 通过 `ValueListenableBuilder` 监听单个任务的字段变更，
  /// 仅本卡片重建，不影响列表中其他卡片。
  Widget _buildTaskItem(DownloadTask task) {
    return AnimatedBuilder(
      animation: task,
      builder: (context, child) {
        final colorScheme = Theme.of(context).colorScheme;
        final rawProgress = task.progress > 1.0
            ? task.progress / 100.0
            : task.progress;
        final isFinished =
            task.isCompleted || task.taskStatus == TaskStatus.completed;
        final isDownloading = task.isDownloading;
        final isPaused = task.isPaused;
        final isSelected = _selectedTaskIds.contains(task.taskId);
        final isInvalidated = task.taskStatus == TaskStatus.invalidated;
        // 单文件 HTTP 视频任务：支持直接进入播放页（边下边播）
        final isHttpVideo =
            task.key?.keyType == kKeyTypeHttp &&
            task.taskId != null &&
            VideoUtil.isVideo(task.filename ?? task.name);

        return GestureDetector(
          onLongPress: !_isBatchMode && !isInvalidated && task.taskId != null
              ? () => _enterBatchMode(task.taskId!)
              : null,
          onTap: _isBatchMode && task.taskId != null
              ? () => _toggleTaskSelection(task.taskId!)
              : !_isBatchMode &&
                    !isInvalidated &&
                    task.key?.keyType == kKeyTypeBt
              ? () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => TaskDetailPage(task: task)),
                )
              : !_isBatchMode && !isInvalidated && isHttpVideo
              ? () => _openPlayer(task.taskId!, 0, task.filename ?? task.name)
              : null,
          child: Opacity(
            opacity: isInvalidated ? 0.4 : 1.0,
            child: Container(
              decoration: BoxDecoration(
                color: colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: colorScheme.outlineVariant,
                  width: 0.5,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    if (_isBatchMode)
                      Checkbox(
                        value: isSelected,
                        onChanged: (_) => _toggleTaskSelection(task.taskId!),
                      ),
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: PulseAnimation(
                        isActive: isDownloading,
                        child: Icon(
                          isFinished
                              ? Icons.check
                              : isPaused
                              ? Icons.pause
                              : Icons.cloud_download,
                          color: TaskStatusStyle.of(
                            task.taskStatus,
                            colorScheme,
                          ),
                          size: 24,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            task.displayName,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          // 进度条：除完成外所有状态均显示
                          if (!isFinished) ...[
                            const SizedBox(height: 6),
                            AnimatedProgress(
                              value: rawProgress.clamp(0.0, 1.0),
                              backgroundColor:
                                  colorScheme.surfaceContainerHighest,
                              valueColor: colorScheme.primary,
                            ),
                          ],
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  // 已下载/总量：除完成外始终显示
                                  isFinished
                                      ? task.taskStatus.description
                                      : _formatProgress(
                                          task.totalDone,
                                          task.totalSize,
                                        ),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              // 右侧信息：下载中显示进度+速率，暂停/其他状态显示状态文字
                              if (isDownloading)
                                Text(
                                  [
                                    task.progressPercent,
                                    FormatUtil.speed(task.downloadRate),
                                  ].where((s) => s.isNotEmpty).join('  '),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                )
                              else if (!isFinished)
                                Text(
                                  task.taskStatus.description,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: TaskStatusStyle.of(
                                      task.taskStatus,
                                      colorScheme,
                                    ),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (!_isBatchMode)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isInvalidated)
                            Text(
                              '已失效',
                              style: TextStyle(
                                fontSize: 11,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          if (isInvalidated) const SizedBox(width: 8),
                          if (!isInvalidated && isHttpVideo)
                            SpringScale(
                              onTap: () => _openPlayer(
                                task.taskId!,
                                0,
                                task.filename ?? task.name,
                              ),
                              child: Icon(
                                Icons.play_circle_outline,
                                color: colorScheme.primary,
                                size: 22,
                              ),
                            ),
                          if (!isInvalidated && isHttpVideo)
                            const SizedBox(width: 12),
                          if (!isInvalidated && !isFinished)
                            SpringScale(
                              onTap: () => _togglePause(task),
                              child: Icon(
                                isPaused ? Icons.play_arrow : Icons.pause,
                                color: colorScheme.primary,
                                size: 22,
                              ),
                            ),
                          if (!isInvalidated && !isFinished)
                            const SizedBox(width: 12),
                          SpringScale(
                            onTap: () => _showDeleteDialog([task]),
                            child: Icon(
                              Icons.delete_outline,
                              color: colorScheme.error,
                              size: 22,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // ========== 导航辅助 ==========

  /// 导航区块显示名称
  static String _sectionLabel(_NavSection section) => switch (section) {
    _NavSection.download => '下载',
    _NavSection.playback => '播放',
    _NavSection.settings => '设置',
  };
}
