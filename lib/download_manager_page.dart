import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import 'components/animations.dart';
import 'components/file_selection_dialog.dart';
import 'components/task_status_style.dart';
import 'download_manager.dart';
import 'download_task.dart';
import 'engine/magnet/magnet_task_handler.dart';
import 'log_manager.dart';
import 'playback/video_player_page.dart';
import 'settings_manager.dart';
import 'settings_page.dart';
import 'task_detail_page.dart';
import 'task_manager.dart';
import 'task_status.dart';
import 'utils/nickname_util.dart';
import 'utils/responsive_layout.dart';
import 'utils/video_util.dart';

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
  final DownloadManager _downloadManager = DownloadManager.instance;
  final TaskManager _taskManager = TaskManager.instance;
  final TextEditingController _magnetController = TextEditingController();
  final LogManager _logManager = LogManager.instance;

  // 批量删除模式
  bool _isBatchMode = false;
  final Set<int> _selectedTaskIds = {};
  bool _deleteLocalFiles = false;

  // 当前导航区块
  _NavSection _section = _NavSection.download;

  @override
  void initState() {
    super.initState();
    _taskManager.addListener(_onTaskDataChanged);
    _initSession();
  }

  @override
  void dispose() {
    _taskManager.removeListener(_onTaskDataChanged);
    _magnetController.dispose();
    _downloadManager.destroy();
    super.dispose();
  }

  void _onTaskDataChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  /// 添加成功后逐个弹出新建 BT 任务的文件选择弹窗（一次性流程）
  ///
  /// 取走 handler 记录的新建待选择任务 id 顺序弹窗：确认（或超时全选）经
  /// confirm_file_selection 转排队下载；取消则任务保持暂停，不再重复弹出。
  Future<void> _showPendingSelectionDialogs() async {
    final ids = MagnetTaskHandler.instance.takePendingSelectionIds();
    for (final id in ids) {
      if (!mounted) return;
      final task = _taskManager[id];
      if (task == null) continue;
      await _showFileSelectionDialog(task);
    }
  }

  /// 显示文件选择对话框
  ///
  /// 对话框内部轮询文件列表（每 2 秒），就绪后展示选择界面。
  /// - 用户确认或超时 30 秒（自动全选）→ 确认文件选择并转排队下载
  /// - 用户取消 → 任务保持暂停
  Future<void> _showFileSelectionDialog(DownloadTask task) async {
    final result = await showDialog<List<int>?>(
      context: context,
      barrierDismissible: false,
      builder: (context) => FileSelectionDialog(task: task, timeoutSeconds: 30),
    );

    if (result == null) {
      _log('取消文件选择，任务保持暂停: ${task.name}');
      return;
    }
    _log('文件选择完成，开始下载: ${task.name}, 选中 ${result.length} 个文件');
    await MagnetTaskHandler.instance.startWithSelectedFiles(
      task,
      result,
      result.length,
    );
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
        badge: _taskManager.tasks.where((t) => t.isDownloading).length,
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
  Widget _navIcon(IconData icon, int badge) {
    final w = Icon(icon);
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
    if (rate <= 0) {
      return '--';
    }
    final totalRemaining = _taskManager.tasks
        .where((t) => t.isDownloading)
        .fold(0, (sum, t) {
          if (t.totalSize < 0 || t.totalDone < 0) {
            return sum;
          }
          return sum + (t.totalSize - t.totalDone).clamp(0, t.totalSize);
        });
    if (totalRemaining <= 0) {
      return '--';
    }
    final seconds = totalRemaining ~/ rate;
    if (seconds < 60) {
      return '$seconds秒';
    } else if (seconds < 60 * 60) {
      return '约${seconds ~/ 60}分钟';
    } else if (seconds < 60 * 60 * 24) {
      return '约${seconds ~/ (60 * 60)}小时';
    } else {
      return '约${seconds ~/ (60 * 60 * 24)}天';
    }
  }

  // ========== 格式化 ==========

  static String _formatSize(int bytes) {
    const kb = 1024;
    const mb = 1024 * 1024;
    const gb = 1024 * 1024 * 1024;
    if (bytes < 0) {
      return '--';
    } else if (bytes < kb) {
      return '$bytes B';
    } else if (bytes < mb) {
      return '${(bytes / kb).toStringAsFixed(1)} KB';
    } else if (bytes < gb) {
      return '${(bytes / mb).toStringAsFixed(1)} MB';
    } else {
      return '${(bytes / gb).toStringAsFixed(1)} GB';
    }
  }

  static String _formatSpeed(int bytesPerSec) {
    const kb = 1024;
    const mb = 1024 * 1024;
    if (bytesPerSec < 0) {
      return '--';
    } else if (bytesPerSec < kb) {
      return '$bytesPerSec B/s';
    } else if (bytesPerSec < mb) {
      return '${(bytesPerSec / kb).toStringAsFixed(1)} KB/s';
    } else {
      return '${(bytesPerSec / mb).toStringAsFixed(1)} MB/s';
    }
  }

  // ========== 初始化 ==========

  Future<void> _initSession() async {
    try {
      _log('初始化下载管理器...');
      if (!Platform.isIOS) {
        _downloadManager.registerHandler(MagnetTaskHandler.instance);
      }
      await _downloadManager.loadTasks();
      await _downloadManager.initializeHandlers();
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
      const torrentGroup = XTypeGroup(
        label: 'torrent',
        extensions: ['torrent'],
      );
      final files = await openFiles(acceptedTypeGroups: [torrentGroup]);
      if (files.isEmpty) {
        _log('用户取消选择');
        return;
      }
      final filePaths = files.map((f) => f.path).toList();
      if (filePaths.isEmpty) {
        _log('未选择有效文件');
        return;
      }
      _log('选择 ${filePaths.length} 个文件');
      final taskIdentity = await _downloadManager.addFileTask(
        filePaths,
        downloadPath,
      );
      if (taskIdentity.isEmpty) {
        _log('添加失败');
        return;
      }
      _log('添加成功: ${taskIdentity.length}个任务');
      // 添加成功后一次性弹出新建任务的文件选择弹窗
      await _showPendingSelectionDialogs();
    } catch (e, stack) {
      _log('添加失败: $e');
      _log('堆栈: $stack');
    }
  }

  Future<void> _addFromMagnet() async {
    final (canProceed, downloadPath) = await SettingsManager.instance
        .checkAndResolveDownloadPath(context);
    if (!canProceed || downloadPath == null || downloadPath.isEmpty) {
      _log('下载路径未就绪，取消添加');
      return;
    }
    final magnetUri = _magnetController.text.trim();
    if (magnetUri.isEmpty) {
      _log('Magnet 链接为空');
      return;
    }
    try {
      _log('添加 Magnet: $magnetUri');
      final infoHashes = await _downloadManager.addLinkTask(
        magnetUri,
        downloadPath,
      );
      if (infoHashes.isEmpty) {
        _log('添加失败（可能该类型任务不支持）');
        return;
      }
      _log('添加成功: ${infoHashes.length}个任务');
      _magnetController.clear();
      // 添加成功后一次性弹出新建任务的文件选择弹窗
      await _showPendingSelectionDialogs();
    } catch (e, stack) {
      _log('添加失败: $e');
      _log('堆栈: $stack');
    }
  }

  /// 显示添加任务底部弹窗
  void _showAddTaskSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '添加下载任务',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.insert_drive_file_outlined),
              title: const Text('选择 Torrent 文件'),
              onTap: () {
                Navigator.pop(context);
                _addFromTorrentFile();
              },
            ),
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('输入 Magnet 链接'),
              onTap: () {
                Navigator.pop(context);
                _showMagnetInputDialog();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showMagnetInputDialog() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加 Magnet 链接'),
        content: TextField(
          controller: _magnetController,
          maxLines: 2,
          decoration: const InputDecoration(
            hintText: 'magnet:?xt=urn:btih:...',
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
              _addFromMagnet();
            },
            child: const Text('添加'),
          ),
        ],
      ),
    );
  }

  void _togglePause(DownloadTask task) async {
    _log('切换任务状态: $task');
    final isPaused = !task.isPaused;
    if (isPaused) {
      await _downloadManager.resumeTask(task);
    } else {
      await _downloadManager.pauseTask(task);
    }
  }

  void _removeTask(DownloadTask task, {bool deleteFiles = false}) async {
    await _downloadManager.deleteTask(task, deleteFiles: deleteFiles);
    _log('移除: ${task.name}');
  }

  void _showDeleteDialog(DownloadTask task) {
    bool deleteFiles = false; // 弹窗内开关：同时删除本地文件（默认关）
    showDialog<void>(
      context: context,
      builder: (context) {
        final colorScheme = Theme.of(context).colorScheme;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('删除任务'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('确定要删除 "${task.name}" 吗？'),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () {
                    setDialogState(() => deleteFiles = !deleteFiles);
                  },
                  child: Row(
                    children: [
                      Checkbox(
                        value: deleteFiles,
                        onChanged: (v) {
                          setDialogState(() => deleteFiles = v ?? false);
                        },
                      ),
                      const SizedBox(width: 4),
                      const Text('同时删除本地文件', style: TextStyle(fontSize: 14)),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  _removeTask(task, deleteFiles: deleteFiles);
                },
                style: TextButton.styleFrom(foregroundColor: colorScheme.error),
                child: const Text('删除'),
              ),
            ],
          ),
        );
      },
    );
  }

  // ========== 批量操作 ==========

  void _enterBatchMode(int initialTaskId) {
    setState(() {
      _isBatchMode = true;
      _selectedTaskIds.clear();
      _selectedTaskIds.add(initialTaskId);
    });
  }

  void _toggleTaskSelection(int taskId) {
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
    _deleteLocalFiles = false;
    final selectedTasks = _taskManager.tasks
        .where((t) => _selectedTaskIds.contains(t.id))
        .toList();
    final displayNames = selectedTasks.take(10).map((t) => t.name).toList();
    if (selectedTasks.length > 10) displayNames.add('...');

    showDialog<void>(
      context: context,
      builder: (context) {
        final colorScheme = Theme.of(context).colorScheme;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('确认删除 ${_selectedTaskIds.length} 项任务?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...displayNames.map(
                  (name) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        color: name == '...'
                            ? colorScheme.onSurfaceVariant
                            : null,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () {
                    setDialogState(
                      () => _deleteLocalFiles = !_deleteLocalFiles,
                    );
                  },
                  child: Row(
                    children: [
                      Checkbox(
                        value: _deleteLocalFiles,
                        onChanged: (v) {
                          setDialogState(() => _deleteLocalFiles = v ?? false);
                        },
                      ),
                      const SizedBox(width: 4),
                      const Text('同时删除本地文件', style: TextStyle(fontSize: 14)),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  _exitBatchMode();
                },
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  _executeBatchDelete();
                },
                style: TextButton.styleFrom(foregroundColor: colorScheme.error),
                child: Text('删除 (${_selectedTaskIds.length})'),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _executeBatchDelete() async {
    final tasksToDelete = _taskManager.tasks
        .where((t) => _selectedTaskIds.contains(t.id))
        .toList();
    for (final task in tasksToDelete) {
      await _downloadManager.deleteTask(task, deleteFiles: _deleteLocalFiles);
      _log('移除: ${task.name}');
    }
    _exitBatchMode();
    _log('批量删除完成: ${tasksToDelete.length} 个任务');
  }

  // ========== 构建 ==========

  @override
  Widget build(BuildContext context) {
    // Material 三段式自适应导航，窗口尺寸变化时按 ScreenType 动态切换：
    // compact 底部 NavigationBar / medium 紧凑 Rail（图标+文字）
    // / expanded 自绘展开侧栏（M3 2024 expanded rail 规格，整行胶囊）。
    return Theme(
      data: Theme.of(
        context,
      ).copyWith(drawerTheme: const DrawerThemeData(width: 260)),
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
  /// [compact] 为 true 时设置区块不带标题头（标题由 AppBar 承担）。
  Widget _buildSectionBody(BuildContext context, {required bool compact}) {
    return switch (_section) {
      _NavSection.download => _buildMainContent(context),
      _NavSection.playback => _buildPlaybackPlaceholder(context),
      _NavSection.settings =>
        compact ? const SettingsBody() : _buildSettingsPanel(context),
    };
  }

  // ========== Compact 布局 (< 600px) ==========

  /// Compact 布局：AppBar + 底部 NavigationBar（下载/播放/设置）
  Widget _buildCompactScaffold(BuildContext context) {
    final items = _navItems();
    return Scaffold(
      appBar: AppBar(title: Text(_sectionLabel(_section))),
      body: Column(
        children: [
          Expanded(child: _buildSectionBody(context, compact: true)),
          _buildStatusBar(context),
        ],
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
    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            if (extended)
              NavigationDrawer(
                selectedIndex: _selectedNavIndex,
                onDestinationSelected: _onNavSelected,
                children: [
                  _buildSidebarHeader(context, extended: true),
                  for (final item in items)
                    NavigationDrawerDestination(
                      icon: _navIcon(item.icon, item.badge),
                      selectedIcon: Icon(item.selectedIcon),
                      label: Text(item.label),
                    ),
                ],
              )
            else
              NavigationRail(
                labelType: NavigationRailLabelType.all,
                selectedIndex: _selectedNavIndex,
                onDestinationSelected: _onNavSelected,
                leading: _buildSidebarHeader(context, extended: false),
                destinations: [
                  for (final item in items)
                    NavigationRailDestination(
                      icon: _navIcon(item.icon, item.badge),
                      selectedIcon: Icon(item.selectedIcon),
                      label: Text(item.label),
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
            _formatSpeed(_totalDownloadRate),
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
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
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
                                    await _downloadManager.resumeTask(t);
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
                                    await _downloadManager.pauseTask(t);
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
              const SizedBox(width: 6),
              // 新建任务（右靠齐，不参与 Wrap）
              FilledButton.icon(
                onPressed: _showAddTaskSheet,
                icon: const Icon(Icons.add, size: 18),
                label: const Text(
                  '新建任务',
                  style: TextStyle(fontSize: _ButtonStyle.fontSize),
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
              : ListView.separated(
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
  void _openPlayer(int taskId, int fileIndex, String title) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            VideoPlayerPage(taskId: taskId, fileIndex: fileIndex, title: title),
      ),
    );
  }

  /// 任务卡片
  Widget _buildTaskItem(DownloadTask task) {
    final colorScheme = Theme.of(context).colorScheme;
    final rawProgress = task.progress > 1.0
        ? task.progress / 100.0
        : task.progress;
    final isFinished =
        task.isCompleted || task.taskStatus == TaskStatus.completed;
    final isDownloading = task.isDownloading;
    final isPaused = task.isPaused;
    final isSelected = _selectedTaskIds.contains(task.id);
    // 单文件 HTTP 视频任务：支持直接进入播放页（边下边播）
    final isHttpVideo =
        task.taskType == DownloadTaskType.http &&
        task.id != null &&
        VideoUtil.isVideo(task.filename ?? task.name);

    return GestureDetector(
      onLongPress: !_isBatchMode && task.id != null
          ? () => _enterBatchMode(task.id!)
          : null,
      onTap: _isBatchMode && task.id != null
          ? () => _toggleTaskSelection(task.id!)
          : !_isBatchMode && DownloadTaskType.isTorrentBased(task.taskType)
          ? () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => TaskDetailPage(task: task)),
            )
          : !_isBatchMode && isHttpVideo
          ? () => _openPlayer(task.id!, 0, task.filename ?? task.name)
          : null,
      child: Container(
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colorScheme.outlineVariant, width: 0.5),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              if (_isBatchMode)
                Checkbox(
                  value: isSelected,
                  onChanged: (_) => _toggleTaskSelection(task.id!),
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
                    color: TaskStatusStyle.of(task.taskStatus, colorScheme),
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
                      task.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (!isFinished) ...[
                      const SizedBox(height: 6),
                      AnimatedProgress(
                        value: rawProgress,
                        backgroundColor: colorScheme.surfaceContainerHighest,
                        valueColor: colorScheme.primary,
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _formatSize(task.totalSize),
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (isDownloading)
                          Text(
                            [
                              task.progressPercent,
                              _formatSpeed(task.downloadRate),
                            ].where((s) => s.isNotEmpty).join('  '),
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.primary,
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
                    if (isHttpVideo)
                      SpringScale(
                        onTap: () => _openPlayer(
                          task.id!,
                          0,
                          task.filename ?? task.name,
                        ),
                        child: Icon(
                          Icons.play_circle_outline,
                          color: colorScheme.primary,
                          size: 22,
                        ),
                      ),
                    if (isHttpVideo) const SizedBox(width: 12),
                    if (!isFinished)
                      SpringScale(
                        onTap: () => _togglePause(task),
                        child: Icon(
                          isPaused ? Icons.play_arrow : Icons.pause,
                          color: colorScheme.primary,
                          size: 22,
                        ),
                      ),
                    const SizedBox(width: 12),
                    SpringScale(
                      onTap: () => _showDeleteDialog(task),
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
