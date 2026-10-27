import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/button/adapt_button.dart';
import 'package:download_app/components/button/hover_glass_button.dart';
import 'package:download_app/components/common/colors.dart';
import 'package:download_app/components/common/sizes.dart';
import 'package:download_app/components/file_tree_list.dart';
import 'package:download_app/components/hover_widget.dart';
import 'package:file_selector/file_selector.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:path/path.dart' as p;

import 'components/animations.dart';
import 'components/common/text_styles.dart';
import 'components/file_selection_dialog.dart';
import 'components/sidebar.dart';
import 'download_task.dart';
import 'engine/download_task_handler.dart';
import 'log_manager.dart';
import 'settings_manager.dart';
import 'settings_page.dart';
import 'task_manager.dart';
import 'task_status.dart';
import 'utils/format_util.dart';
import 'utils/responsive_layout.dart';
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

  // 选择模式
  bool _isSelectMode = false;
  final Set<DownloadTask> _selectedTasks = {};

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
  List<
    ({_NavSection section, IconData icon, IconData selectedIcon, String label, int badge, Widget content, bool visible})
  >
  _navItems(BuildContext context) {
    return [
      (
        section: _NavSection.download,
        icon: CupertinoIcons.cloud_download,
        selectedIcon: CupertinoIcons.cloud_download_fill,
        label: _sectionLabel(_NavSection.download),
        badge: _taskManager.tasks.where((t) => t.taskStatus == TaskStatus.downloading).length,
        content: _buildMainContent(context),
        visible: true,
      ),
      (
        section: _NavSection.playback,
        icon: CupertinoIcons.play_circle,
        selectedIcon: CupertinoIcons.play_circle_fill,
        label: _sectionLabel(_NavSection.playback),
        badge: 0,
        content: _buildPlaybackPlaceholder(context),
        visible: false, // 暂时隐藏播放功能
      ),
      (
        section: _NavSection.settings,
        icon: CupertinoIcons.settings,
        selectedIcon: CupertinoIcons.settings_solid,
        label: _sectionLabel(_NavSection.settings),
        badge: 0,
        content: const SettingsBody(),
        visible: true,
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
    final totalRemaining = _taskManager.tasks.where((t) => t.isDownloading).fold(0, (sum, t) {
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
    final (canProceed, downloadPath) = await SettingsManager.instance.checkAndResolveDownloadPath(context);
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
          final ok = await _addSingleTorrent(handler, torrentPaths.single, downloadPath);
          _log(ok ? '添加成功: 1个任务' : '添加失败');
        } else {
          // 多文件（批量）：逐个解析，默认全选下载
          var added = 0;
          for (final path in torrentPaths) {
            final parsed = await handler.prepareTorrentFile(path);
            if (parsed == null) continue;
            final hash = await handler.addTorrentFiles(infoHash: parsed.infoHash, torrentFile: path);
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
  Future<bool> _addSingleTorrent(DownloadTaskHandler handler, String torrentPath, String downloadPath) async {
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
      pageBuilder: (context, _, __) => FileSelectionDialog(title: p.basename(torrentPath), files: parsed.files),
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
            child: Padding(padding: EdgeInsets.all(24), child: CupertinoActivityIndicator(radius: 14)),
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
    final lines = raw.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty);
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

  /// 全部开始（恢复所有暂停任务）
  Future<void> _startAllTasks() async {
    final pausedTasks = _taskManager.tasks.where((t) => t.isPaused).toList();
    for (final task in pausedTasks) {
      final error = await _handler.resumeTask(task);
      if (error != null) {
        _showError(error);
        break;
      }
    }
  }

  /// 全部暂停（暂停所有下载中任务）
  Future<void> _pauseAllTasks() async {
    final downloadingTasks = _taskManager.tasks.where((t) => t.isDownloading).toList();
    for (final task in downloadingTasks) {
      final error = await _handler.pauseTask(task);
      if (error != null) {
        _showError(error);
        break;
      }
    }
  }

  /// 删除确认对话框（支持单个 / 批量）
  void _showDeleteDialog(Set<DownloadTask> tasks) {
    bool deleteFiles = false;
    final count = tasks.length;
    showCupertinoDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            return CupertinoAlertDialog(
              title: const Text('删除'),
              content: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: GestureDetector(
                  onTap: () {
                    setDialogState(() {
                      deleteFiles = !deleteFiles;
                    });
                  },
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Transform.scale(
                        scale: AppSizes.isMobile() ? 1.3 : 1.2,
                        child: CupertinoCheckbox(
                          value: deleteFiles,
                          shape: const CircleBorder(),
                          onChanged: (v) {
                            setDialogState(() {
                              deleteFiles = v ?? false;
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Flexible(child: Text('同时删除本地文件')),
                    ],
                  ),
                ),
              ),
              actions: [
                HoverWidget(
                  child: CupertinoDialogAction(
                    onPressed: () {
                      Navigator.pop(dialogCtx);
                      if (_isSelectMode) _exitSelectMode();
                    },
                    child: const Text('取消'),
                  ),
                ),
                HoverWidget(
                  child: CupertinoDialogAction(
                    isDestructiveAction: true,
                    onPressed: () async {
                      Navigator.pop(dialogCtx);

                      for (final task in tasks) {
                        await _handler.deleteTask(task, deleteFiles: deleteFiles);
                        _log('移除: ${task.name}');
                      }

                      if (_isSelectMode) _exitSelectMode();
                    },
                    child: Text(count > 1 ? '删除 ($count)' : '删除'),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ========== 批量操作 ==========

  // 进入选择模式
  void _enterSelectMode(DownloadTask? task) {
    setState(() {
      _isSelectMode = true;
      _selectedTasks.clear();
      if (task != null) {
        _selectedTasks.add(task);
      }
    });
  }

  void _toggleTaskSelection(DownloadTask task) {
    setState(() {
      if (_selectedTasks.contains(task)) {
        _selectedTasks.remove(task);
      } else {
        _selectedTasks.add(task);
      }
    });
  }

  // 进入全选模式
  void _enterSelectAllMode() {
    setState(() {
      _isSelectMode = true;
      _selectedTasks.clear();
      _selectedTasks.addAll(_taskManager.tasks);
    });
  }

  // 退出选择模式
  void _exitSelectMode() {
    setState(() {
      _isSelectMode = false;
      _selectedTasks.clear();
    });
  }

  // ========== 构建 ==========

  @override
  Widget build(BuildContext context) {
    return ResponsiveBuilder(
      builder: (context, screenType) {
        return switch (screenType) {
          ScreenType.compact => _buildMobileScaffold(context),
          ScreenType.medium || ScreenType.expanded => _buildSidebarScaffold(context),
        };
      },
    );
  }

  /// 主内容区
  Widget _buildSectionBody(BuildContext context) {
    return SafeArea(
      child: Container(
        color: CupertinoColors.secondarySystemBackground.resolveFrom(context),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        child: IndexedStack(
          index: _section.index,
          children: [_buildMainContent(context), _buildPlaybackPlaceholder(context), const SettingsBody()],
        ),
      ),
    );
  }

  /// 移动端布局：Compact 模式
  Widget _buildMobileScaffold(BuildContext context) {
    final items = _navItems(context);
    return GlassScaffold(
      backgroundColor: CupertinoColors.secondarySystemBackground.resolveFrom(context),
      body: SafeArea(
        child: IndexedStack(index: _section.index, children: [for (final item in items) item.content]),
      ),
    );
  }

  // ========== 侧边栏布局 (>= 600px) ==========

  /// 侧边栏布局：常驻侧栏 + 主内容 + 底部状态栏。
  ///
  /// 通过 [ScreenTypeProvider] 获取当前屏幕类型，[AppSidebar] 内部自动切换
  /// medium（紧凑档 72pt）/ expanded（展开档 256pt）两档布局。
  Widget _buildSidebarScaffold(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: CupertinoColors.secondarySystemBackground.resolveFrom(context),
      child: Row(
        children: [
          // 自绘侧栏
          AppSidebar(
            currentIndex: _selectedNavIndex,
            onTap: _onNavSelected,
            items: _navItems(context).where((item) => item.visible).toList(),
          ),
          // 分割线
          Container(width: 1, color: CupertinoColors.separator.resolveFrom(context)),
          Expanded(
            child: Column(children: [Expanded(child: _buildSectionBody(context))]),
          ),
        ],
      ),
    );
  }

  // ========== 播放占位页 ==========

  /// 播放占位页（功能开发中）
  Widget _buildPlaybackPlaceholder(BuildContext context) {
    final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(context);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          BounceIn(child: Icon(CupertinoIcons.play_circle, size: 64, color: secondaryLabelColor)),
          const SizedBox(height: 16),
          Text('播放功能开发中', style: TextStyle(color: secondaryLabelColor, fontSize: 16)),
        ],
      ),
    );
  }

  // ========== 底部状态栏 ==========

  /// 底部状态栏组件
  Widget _buildStatusBar(BuildContext context) {
    final brightness = CupertinoTheme.of(context).brightness ?? Brightness.light;
    final screenType = ScreenTypeProvider.of(context);
    final calloutTextStyle = AppTextStyles.callout(brightness, screenType);

    // 无下载任务时隐藏
    /*if (_totalDownloadRate <= 0 && _remainingTime == '--') {
      return const SizedBox.shrink();
    }*/
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          // 下载速度
          Icon(CupertinoIcons.arrow_down, size: calloutTextStyle.fontSize, color: calloutTextStyle.color),
          const SizedBox(width: 2),
          Text(FormatUtil.speed(_totalDownloadRate), style: calloutTextStyle),
          // 分隔符
          const SizedBox(width: 16),
          // 剩余时间
          Icon(CupertinoIcons.clock, size: calloutTextStyle.fontSize, color: calloutTextStyle.color),
          const SizedBox(width: 2),
          Text(_remainingTime, style: calloutTextStyle),
        ],
      ),
    );
  }

  double _getScale(ScreenType screenType) {
    return screenType == ScreenType.expanded ? 0.85 : 1.0;
  }

  // ========== 主内容区 ==========

  Widget _buildOperationGlassMenu({
    required BuildContext context,
    required IconData icon,
    List<Widget> items = const [],
  }) {
    return GlassMenu(
      triggerBuilder: (context, toggle) => HoverGlassButton(icon: icon, style: GlassButtonStyle.filled, onTap: toggle),
      items: items,
    );
  }

  Widget _buildOperationGlassMenuItem({
    required BuildContext context,
    required String title,
    required IconData iconTitle,
    required VoidCallback onTap,
    bool enabled = true,
  }) {
    final brightness = CupertinoTheme.of(context).brightness ?? Brightness.light;
    final screenType = ScreenBreakpoints.typeOf(MediaQuery.of(context).size.width);
    final scale = _getScale(screenType);
    return GlassMenuItem(
      title: title,
      titleStyle: TextStyle(color: AppColors.label(brightness), fontSize: 17 * scale, fontWeight: FontWeight.w400),
      icon: Icon(iconTitle, color: AppColors.label(brightness), size: 20 * scale),
      height: 44 * scale,
      enabled: enabled,
      onTap: onTap,
    );
  }

  /// 主内容区
  Widget _buildMainContent(BuildContext context) {
    final brightness = CupertinoTheme.of(context).brightness ?? Brightness.light;
    final screenType = ScreenBreakpoints.typeOf(MediaQuery.of(context).size.width);

    final tasks = _taskManager.tasks;
    final downloadingCount = _taskManager.tasks.where((t) => t.isDownloading).length;
    final pausedCount = _taskManager.tasks.where((t) => t.isPaused).length;
    final totalCount = _taskManager.tasks.length;

    double operationHeight = AppSizes.title1(screenType);
    double scale = _getScale(screenType);

    return GestureDetector(
      onDoubleTap: () => {},
      onDoubleTapCancel: () => {},
      onDoubleTapDown: null,
      child: Stack(
        children: [
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (!_isSelectMode)
                      _buildOperationGlassMenu(
                        context: context,
                        icon: CupertinoIcons.add,
                        items: [
                          _buildOperationGlassMenuItem(
                            context: context,
                            title: '添加链接',
                            iconTitle: CupertinoIcons.link,
                            onTap: () => _showMagnetInputDialog(),
                          ),
                          _buildOperationGlassMenuItem(
                            context: context,
                            title: '添加 BT',
                            iconTitle: CupertinoIcons.bluetooth,
                            onTap: () => _addFromTorrentFile(),
                          ),
                        ],
                      ),

                    // 操作菜单（全部开始/暂停/选择/设置）
                    if (!_isSelectMode) ...[
                      const SizedBox(width: 8),
                      _buildOperationGlassMenu(
                        context: context,
                        icon: CupertinoIcons.line_horizontal_3_decrease,
                        items: [
                          _buildOperationGlassMenuItem(
                            context: context,
                            title: '全部开始',
                            iconTitle: CupertinoIcons.play_arrow,
                            enabled: downloadingCount > 0,
                            onTap: () => _startAllTasks(),
                          ),
                          _buildOperationGlassMenuItem(
                            context: context,
                            title: '全部暂停',
                            iconTitle: CupertinoIcons.pause,
                            enabled: pausedCount > 0,
                            onTap: () => _pauseAllTasks(),
                          ),
                          _buildOperationGlassMenuItem(
                            context: context,
                            title: '选择',
                            iconTitle: CupertinoIcons.checkmark_circle,
                            onTap: () => _enterSelectMode(null),
                          ),
                          if (!_isSelectMode)
                            _buildOperationGlassMenuItem(
                              context: context,
                              title: '全部选择',
                              iconTitle: CupertinoIcons.square_on_square,
                              onTap: () => _enterSelectAllMode(),
                            ),
                          if (screenType != ScreenType.expanded)
                            _buildOperationGlassMenuItem(
                              context: context,
                              title: '设置',
                              iconTitle: CupertinoIcons.gear_big,
                              onTap: () =>
                                  Navigator.push(context, CupertinoPageRoute(builder: (_) => const SettingsPage())),
                            ),
                        ],
                      ),
                    ],

                    // 全选/取消 mobile && 选择模式
                    if (_isSelectMode) ...[
                      const SizedBox(width: 12),
                      HoverGlassButton(
                        onTap: () => _exitSelectMode(),
                        text: "取消",
                        width: 60,
                        height: 40,
                        textStyle: TextStyle(fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(width: 8),
                      HoverGlassButton(
                        onTap: () => _enterSelectAllMode(),
                        width: 60,
                        height: 40,
                        text: "全选",
                        textStyle: TextStyle(fontWeight: FontWeight.w500),
                      ),
                    ],
                    const SizedBox(width: 12),
                  ],
                ),
              ),
              GlassDivider(thickness: 1, color: CupertinoColors.systemGrey3.resolveFrom(context)),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  itemCount: tasks.length,
                  separatorBuilder: (_, _) =>
                      GlassDivider(thickness: 1, color: CupertinoColors.systemGrey4.resolveFrom(context)),
                  itemBuilder: (context, index) {
                    return _buildTaskItem(tasks[index]);
                  },
                ),
              ),
              _buildStatusBar(context),
            ],
          ),

          // 悬浮删除按钮（右下角）- 仅在选择模式下显示
          if (_isSelectMode)
            Positioned(
              right: 12,
              bottom: 12,
              child: HoverGlassButton(
                onTap: () => _showDeleteDialog(_selectedTasks),
                text: "删除",
                width: 60,
                height: 40,
                textStyle: TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
        ],
      ),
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
        builder: (_) => VideoPlayerPage(taskId: taskId, fileIndex: fileIndex, title: title),
      ),
    );
  }

  void _openFile(DownloadTask task) {}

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
        final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(context);
        final systemGrey5Color = CupertinoColors.systemGrey5.resolveFrom(context);
        final rawProgress = task.progress > 1.0 ? task.progress / 100.0 : task.progress;
        final isFinished = task.isCompleted || task.taskStatus == TaskStatus.completed;
        final isDownloading = task.isDownloading;
        final isPaused = task.isPaused;
        final isSelected = _selectedTasks.contains(task);
        final isInvalidated = task.taskStatus == TaskStatus.invalidated;
        double scale = AppSizes.getScale();

        TextStyle secondaryLabelTextStyle = TextStyle(
          color: CupertinoColors.secondaryLabel.resolveFrom(context),
          fontSize: 13 * scale,
        );
        TextStyle labelTextStyle = TextStyle(color: CupertinoColors.label.resolveFrom(context), fontSize: 17 * scale);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () => _enterSelectMode(task),
          onTap: _isSelectMode ? () => _toggleTaskSelection(task) : () => _openFile(task),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                // 文件图标
                SizedBox(
                  width: 44 * scale,
                  height: 44 * scale,
                  child: Icon(FileUtil.getFileIcon(task.originalRootName), size: 40 * scale),
                ),
                const SizedBox(width: 8),
                // 文件信息
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(task.name, style: labelTextStyle, maxLines: 2, overflow: TextOverflow.ellipsis),
                      Row(
                        children: [
                          Text(FormatUtil.size(task.totalSize), style: secondaryLabelTextStyle),
                          const Spacer(),
                          if (task.isDownloading)
                            Text(FormatUtil.speed(task.downloadRate), style: secondaryLabelTextStyle)
                          else if (task.isPaused)
                            Text("已暂停", style: secondaryLabelTextStyle),
                        ],
                      ),
                    ],
                  ),
                ),

                // 操作按钮
                const SizedBox(width: 8),
                SizedBox(
                  width: 44 * scale,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_isSelectMode)
                        CupertinoCheckbox(value: isSelected, onChanged: (_) => _toggleTaskSelection(task))
                      else if (task.isPaused)
                        HoverGlassButton(
                          icon: CupertinoIcons.arrow_down,
                          height: 30,
                          iconColor: CupertinoColors.secondaryLabel.resolveFrom(context),
                          onTap: () => {},
                        )
                      else if (task.isDownloading)
                        HoverGlassButton(
                          icon: CupertinoIcons.pause,
                          height: 30,
                          iconColor: CupertinoColors.secondaryLabel.resolveFrom(context),
                          onTap: () => {},
                        ),
                    ],
                  ),
                ),
              ],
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
