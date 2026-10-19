import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/button/adapt_button.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;

import 'components/animations.dart';
import 'components/common/text_styles.dart';
import 'components/file_selection_dialog.dart';
import 'components/sidebar.dart';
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

class _DownloadManagerPageState extends State<DownloadManagerPage> {
  final DownloadTaskHandler _handler = DownloadTaskHandler.instance;
  final TaskManager _taskManager = TaskManager.instance;
  final TextEditingController _magnetController = TextEditingController();
  final LogManager _logManager = LogManager.instance;

  // Compact 档标签控制器
  late final CupertinoTabController _tabController = CupertinoTabController()
    ..addListener(_onTabChanged);

  // 批量删除模式
  bool _isBatchMode = false;
  final Set<String> _selectedTaskIds = {};

  // 当前导航区块
  _NavSection _section = _NavSection.download;

  @override
  void initState() {
    super.initState();
    _taskManager.addListener(_onTaskDataChanged);
    // 延迟到首帧后执行，确保 LogManager 已初始化
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initSession();
    });
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _taskManager.removeListener(_onTaskDataChanged);
    _magnetController.dispose();
    _handler.destroy();
    super.dispose();
  }

  void _onTaskDataChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  /// 标签切换回调：同步 _section 状态
  void _onTabChanged() {
    setState(() => _section = _NavSection.values[_tabController.index]);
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
  /// 供 CupertinoTabBar / 自绘侧栏共享，消除重复。
  List<({IconData icon, IconData selectedIcon, String label, int badge})>
  _navItems() {
    return [
      (
        icon: CupertinoIcons.cloud_download,
        selectedIcon: CupertinoIcons.cloud_download_fill,
        label: _sectionLabel(_NavSection.download),
        badge: _taskManager.tasks
            .where((t) => t.taskStatus == TaskStatus.downloading)
            .length,
      ),
      (
        icon: CupertinoIcons.play_circle,
        selectedIcon: CupertinoIcons.play_circle_fill,
        label: _sectionLabel(_NavSection.playback),
        badge: 0,
      ),
      (
        icon: CupertinoIcons.settings,
        selectedIcon: CupertinoIcons.settings_solid,
        label: _sectionLabel(_NavSection.settings),
        badge: 0,
      ),
    ];
  }

  /// 按元数据构造带徽标的图标（badge<=0 时不显示徽标）。
  Widget _navIcon(IconData icon, int badge, {Color? color}) {
    final w = Icon(icon, color: color);
    // TODO: 实现 Cupertino 风格的 Badge
    return badge > 0 ? w : w;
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

    final selected = await showGeneralDialog<List<int>>(
      context: context,
      barrierDismissible: false,
      barrierLabel: '文件选择',
      barrierColor: const Color(0x51000000),
      pageBuilder: (context, _, __) => FileSelectionDialog(
        title: p.basename(torrentPath),
        files: parsed.files,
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
    showCupertinoDialog(
      context: context,
      builder: (_) => const PopScope(
        canPop: false,
        child: Center(
          child: CupertinoPopupSurface(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CupertinoActivityIndicator(radius: 14),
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

  /// 显示错误提示（待实现 Cupertino 风格提示）
  void _showError(String message) {
    // TODO: 实现 Cupertino 风格的错误提示
    debugPrint('[ERROR] $message');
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
    showCupertinoDialog<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('添加链接'),
        content: CupertinoTextField(
          controller: _magnetController,
          maxLines: 8,
          placeholder: 'magnet / http 链接或 info hash，每行一个',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () {
              Navigator.pop(context);
              _magnetController.clear();
            },
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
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
    showCupertinoDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final brightness =
            CupertinoTheme.of(dialogCtx).brightness ?? Brightness.light;
        final screenType = ScreenBreakpoints.typeOf(
          MediaQuery.of(dialogCtx).size.width,
        );
        final bodyStyle = AppleTextStyles.body(brightness, screenType);
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) => CupertinoAlertDialog(
            title: const Text('删除任务'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CupertinoCheckbox(
                  value: deleteFiles,
                  onChanged: (v) =>
                      setDialogState(() => deleteFiles = v ?? false),
                ),
                const SizedBox(height: 4),
                Text('删除本地文件', style: bodyStyle),
              ],
            ),
            actions: [
              CupertinoDialogAction(
                onPressed: () {
                  Navigator.pop(context);
                  if (_isBatchMode) _exitBatchMode();
                },
                child: Text('取消', style: bodyStyle),
              ),
              CupertinoDialogAction(
                isDestructiveAction: true,
                onPressed: () async {
                  Navigator.pop(context);
                  for (final task in tasks) {
                    await _handler.deleteTask(task, deleteFiles: deleteFiles);
                    _log('移除: ${task.displayName}');
                  }
                  if (_isBatchMode) _exitBatchMode();
                },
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
    return ResponsiveBuilder(
      builder: (context, screenType) {
        return switch (screenType) {
          ScreenType.compact => _buildCompactScaffold(context),
          ScreenType.medium ||
          ScreenType.expanded => _buildSidebarScaffold(context),
        };
      },
    );
  }

  /// 主内容区
  Widget _buildSectionBody(BuildContext context) {
    return SafeArea(
      child: Container(
        color: CupertinoColors.systemGroupedBackground.resolveFrom(context),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        child: IndexedStack(
          index: _section.index,
          children: [
            _buildMainContent(context),
            _buildPlaybackPlaceholder(context),
            const SettingsBody(),
          ],
        ),
      ),
    );
  }

  /// 按标签索引返回对应页面内容（供 CupertinoTabScaffold.tabBuilder 使用）
  Widget _buildTabContent(int index) {
    return switch (_NavSection.values[index]) {
      _NavSection.download => _buildMainContent(context),
      _NavSection.playback => _buildPlaybackPlaceholder(context),
      _NavSection.settings => const SettingsBody(),
    };
  }

  // ========== Compact 布局 (< 600px) ==========

  /// Compact 布局：底部 CupertinoTabBar（下载/播放/设置），无 AppBar
  Widget _buildCompactScaffold(BuildContext context) {
    final items = _navItems();
    return CupertinoTabScaffold(
      controller: _tabController,
      backgroundColor: CupertinoColors.systemGroupedBackground.resolveFrom(
        context,
      ),
      tabBar: CupertinoTabBar(
        items: [
          for (final item in items)
            BottomNavigationBarItem(
              icon: _navIcon(
                item.icon,
                item.badge,
                color: CupertinoColors.inactiveGray.resolveFrom(context),
              ),
              activeIcon: _navIcon(
                item.selectedIcon,
                0,
                color: CupertinoColors.activeBlue.resolveFrom(context),
              ),
              label: item.label,
            ),
        ],
      ),
      tabBuilder: (context, index) {
        return CupertinoTabView(
          builder: (context) {
            return Stack(
              children: [
                Column(children: [Expanded(child: _buildTabContent(index))]),
              ],
            );
          },
        );
      },
    );
  }

  // ========== 侧边栏布局 (>= 600px) ==========

  /// 侧边栏布局：常驻侧栏 + 主内容 + 底部状态栏。
  ///
  /// 通过 [ScreenTypeProvider] 获取当前屏幕类型，[AppSidebar] 内部自动切换
  /// medium（紧凑档 72pt）/ expanded（展开档 256pt）两档布局。
  Widget _buildSidebarScaffold(BuildContext context) {
    return CupertinoPageScaffold(
      // 设置与内容区相同的背景色，避免 Container 未填满时透出默认白色
      backgroundColor: CupertinoColors.systemGroupedBackground.resolveFrom(
        context,
      ),
      child: Row(
        children: [
          // 自绘侧栏
          AppSidebar(
            currentIndex: _selectedNavIndex,
            onTap: _onNavSelected,
            items: _navItems(),
          ),
          // 分割线
          Container(
            width: 1,
            color: CupertinoColors.separator.resolveFrom(context),
          ),
          Expanded(
            child: Column(
              children: [Expanded(child: _buildSectionBody(context))],
            ),
          ),
        ],
      ),
    );
  }

  // ========== 播放占位页 ==========

  /// 播放占位页（功能开发中）
  Widget _buildPlaybackPlaceholder(BuildContext context) {
    final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(
      context,
    );
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          BounceIn(
            child: Icon(
              CupertinoIcons.play_circle,
              size: 64,
              color: secondaryLabelColor,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '播放功能开发中',
            style: TextStyle(color: secondaryLabelColor, fontSize: 16),
          ),
        ],
      ),
    );
  }

  // ========== 底部状态栏 ==========

  /// 底部状态栏组件
  Widget _buildStatusBar(BuildContext context) {
    final brightness =
        CupertinoTheme.of(context).brightness ?? Brightness.light;
    final screenType = ScreenTypeProvider.of(context);
    final calloutTextStyle = AppleTextStyles.callout(brightness, screenType);

    // 无下载任务时隐藏
    /*if (_totalDownloadRate <= 0 && _remainingTime == '--') {
      return const SizedBox.shrink();
    }*/
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          // 下载速度
          Icon(
            CupertinoIcons.arrow_down,
            size: calloutTextStyle.fontSize,
            color: calloutTextStyle.color,
          ),
          const SizedBox(width: 2),
          Text(FormatUtil.speed(_totalDownloadRate), style: calloutTextStyle),
          // 分隔符
          const SizedBox(width: 16),
          // 剩余时间
          Icon(
            CupertinoIcons.clock,
            size: calloutTextStyle.fontSize,
            color: calloutTextStyle.color,
          ),
          const SizedBox(width: 2),
          Text(_remainingTime, style: calloutTextStyle),
        ],
      ),
    );
  }

  // ========== 主内容区 ==========

  /// 主内容区
  Widget _buildMainContent(BuildContext context) {
    final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(
      context,
    );
    final cupertinoTextTheme = CupertinoTheme.of(context).textTheme;
    final textStyle = cupertinoTextTheme.textStyle;
    final tasks = _taskManager.tasks;
    final downloadingCount = _taskManager.tasks
        .where((t) => t.isDownloading)
        .length;
    final totalCount = _taskManager.tasks.length;
    final selectedCount = _selectedTaskIds.length;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  // 选择/取消
                  _buildTaskOperationBtn(
                    onPressed: () {
                      setState(() {
                        _isBatchMode = !_isBatchMode;
                        if (!_isBatchMode) _selectedTaskIds.clear();
                      });
                    },
                    preIcon: Icon(
                      _isBatchMode
                          ? CupertinoIcons.xmark
                          : CupertinoIcons.checkmark,
                      color: textStyle.color,
                      size: textStyle.fontSize,
                    ),
                    child: Text(_isBatchMode ? '取消' : '选择', style: textStyle),
                  ),
                  // 删除
                  if (_isBatchMode) ...[
                    _buildTaskOperationBtn(
                      onPressed: selectedCount > 0
                          ? _showBatchDeleteDialog
                          : null,
                      preIcon: selectedCount > 0
                          ? Icon(
                              CupertinoIcons.trash,
                              color: textStyle.color,
                              size: textStyle.fontSize,
                            )
                          : null,
                      child: Text(
                        '删除',
                        style: selectedCount > 0 ? textStyle : null,
                      ),
                    ),
                  ] else ...[
                    // 全部开始
                    _buildTaskOperationBtn(
                      onPressed: downloadingCount < totalCount
                          ? () async {
                              for (final t in _taskManager.tasks) {
                                if (t.isPaused) {
                                  await _handler.resumeTask(t);
                                }
                              }
                            }
                          : null,
                      preIcon: Icon(
                        CupertinoIcons.play_arrow,
                        color: textStyle.color,
                        size: textStyle.fontSize,
                      ),
                      child: Text('全部开始', style: textStyle),
                    ),
                    // 全部暂停
                    _buildTaskOperationBtn(
                      onPressed: downloadingCount > 0
                          ? () async {
                              for (final t in _taskManager.tasks) {
                                if (t.isDownloading) {
                                  await _handler.pauseTask(t);
                                }
                              }
                            }
                          : null,
                      preIcon: Icon(
                        CupertinoIcons.pause,
                        color: textStyle.color,
                        size: textStyle.fontSize,
                      ),
                      child: Text('全部暂停', style: textStyle),
                    ),
                  ],
                  // 添加任务
                  CupertinoMenuAnchor(
                    menuChildren: [
                      CupertinoMenuItem(
                        leading: Icon(
                          CupertinoIcons.link,
                          color: textStyle.color,
                          size: textStyle.fontSize,
                        ),
                        onPressed: () => _showMagnetInputDialog(),
                        child: Text('添加链接', style: textStyle),
                      ),
                      CupertinoMenuItem(
                        leading: Icon(
                          CupertinoIcons.bluetooth,
                          color: textStyle.color,
                          size: textStyle.fontSize,
                        ),
                        onPressed: () => _addFromTorrentFile(),
                        child: Text('添加 BT', style: textStyle),
                      ),
                    ],
                    builder: (context, controller, child) {
                      return _buildTaskOperationBtn(
                        onPressed: () => controller.open(),
                        child: Text('添加任务', style: textStyle),
                        preIcon: Icon(
                          CupertinoIcons.plus,
                          color: textStyle.color,
                          size: textStyle.fontSize,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),

        Expanded(
          child: tasks.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      BounceIn(
                        child: Icon(
                          CupertinoIcons.cloud_download,
                          size: 64,
                          color: secondaryLabelColor,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '暂无下载任务',
                        style: TextStyle(
                          color: secondaryLabelColor,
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
        _buildStatusBar(context),
      ],
    );
  }

  Widget _buildTaskOperationBtn({
    required Widget child,
    VoidCallback? onPressed,
    Color? color,
    Icon? preIcon,
    Icon? sufIcon,
  }) {
    return AdaptButton(
      onPressed: onPressed,
      sizeStyle: CupertinoButtonSize.small,
      color: color,
      preIcon: preIcon,
      sufIcon: sufIcon,
      child: child,
    );
  }

  /// 进入播放页（边下边播）
  void _openPlayer(String taskId, int fileIndex, String title) {
    Navigator.push(
      context,
      CupertinoPageRoute(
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
        final primaryColor = CupertinoTheme.of(context).primaryColor;
        final systemRedColor = CupertinoColors.systemRed.resolveFrom(context);
        final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(
          context,
        );
        final systemGrey5Color = CupertinoColors.systemGrey5.resolveFrom(
          context,
        );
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
                  CupertinoPageRoute(
                    builder: (_) => TaskDetailPage(task: task),
                  ),
                )
              : !_isBatchMode && !isInvalidated && isHttpVideo
              ? () => _openPlayer(task.taskId!, 0, task.filename ?? task.name)
              : null,
          child: Opacity(
            opacity: isInvalidated ? 0.4 : 1.0,
            child: Container(
              decoration: BoxDecoration(
                color: systemGrey5Color,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: CupertinoColors.separator.resolveFrom(context),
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
                      CupertinoCheckbox(
                        value: isSelected,
                        onChanged: (_) => _toggleTaskSelection(task.taskId!),
                      ),
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: CupertinoColors.systemGrey4.resolveFrom(context),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: PulseAnimation(
                        isActive: isDownloading,
                        child: Icon(
                          isFinished
                              ? CupertinoIcons.check_mark
                              : isPaused
                              ? CupertinoIcons.pause
                              : CupertinoIcons.cloud_download,
                          color: TaskStatusStyle.of(task.taskStatus, context),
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
                              backgroundColor: CupertinoColors.systemGrey4
                                  .resolveFrom(context),
                              valueColor: primaryColor,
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
                                    color: secondaryLabelColor,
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
                                    color: primaryColor,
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
                                      context,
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
                                color: secondaryLabelColor,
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
                                CupertinoIcons.play_circle,
                                color: primaryColor,
                                size: 22,
                              ),
                            ),
                          if (!isInvalidated && isHttpVideo)
                            const SizedBox(width: 12),
                          if (!isInvalidated && !isFinished)
                            SpringScale(
                              onTap: () => _togglePause(task),
                              child: Icon(
                                isPaused
                                    ? CupertinoIcons.play_arrow
                                    : CupertinoIcons.pause,
                                color: primaryColor,
                                size: 22,
                              ),
                            ),
                          if (!isInvalidated && !isFinished)
                            const SizedBox(width: 12),
                          SpringScale(
                            onTap: () => _showDeleteDialog([task]),
                            child: Icon(
                              CupertinoIcons.trash,
                              color: systemRedColor,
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
