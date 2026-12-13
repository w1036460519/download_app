import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/utils/file_icon.dart';
import 'package:download_app/utils/format_util.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'components/add_task_dialog.dart';
import 'components/add_task_popup.dart';
import 'components/delete_tasks_dialog.dart';
import 'components/list_selection_checkbox.dart';
import 'components/sort_menu_item.dart';
import 'components/mobile_download_confirmation.dart';
import 'components/task_status_row.dart';
import 'download_detail_page.dart';
import 'download_task.dart';
import 'engine/download_task_handler.dart';
import 'pages/desktop/delete_tasks_dialog.dart';
import 'pages/desktop/desktop_drawer.dart';
import 'pages/desktop/disk_icon.dart';
import 'pages/desktop/name_tooltip.dart';
import 'pages/desktop/task_toolbar.dart';
import 'settings_manager.dart';
import 'task_manager.dart';
import 'task_status.dart';
import 'utils/app_colors.dart';

part 'pages/desktop/task_list.dart';

/// 两端共享任务操作和筛选状态，桌面布局独立构建。
class DownloadCompactPage extends StatefulWidget {
  final GlassTabBar? bottomBar;

  const DownloadCompactPage({super.key, this.bottomBar, this.desktop = false});
  final bool desktop;

  @override
  State<StatefulWidget> createState() => _DownloadCompactPageState();
}

enum DownloadFilterEnum {
  all('全部'),
  downloading('下载中'),
  paused('已暂停'),
  completed('已完成');

  final String text;

  const DownloadFilterEnum(this.text);
  bool matches(DownloadTask task) => switch (this) {
    all => true,
    downloading => task.taskStatus == TaskStatus.downloading || task.taskStatus == TaskStatus.resolving,
    paused => task.taskStatus == TaskStatus.paused,
    completed => task.taskStatus == TaskStatus.completed,
  };
}

class _DownloadCompactPageState extends State<DownloadCompactPage> {
  DownloadFilterEnum _selectedFilterEnum = DownloadFilterEnum.all;
  bool _isSelectMode = false;
  bool _isSearching = false;
  String _query = '';
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();

  static const _storageChannel = MethodChannel('leopard/disk_space');
  final _transfer = ValueNotifier((count: 0, resolving: 0, download: 0, upload: 0, remaining: 0, free: null as int?));
  Timer? _transferTimer;

  final Set<DownloadTask> _pendingActions = {};

  final Set<DownloadTask> _selectedTasks = {};

  static const _sortOptions = [TaskSortMode.addedTime, TaskSortMode.name, TaskSortMode.size];

  TaskSortMode get _sortMode {
    final mode = SettingsManager.instance.sortMode;
    return _sortOptions.contains(mode) ? mode : TaskSortMode.addedTime;
  }

  List<DownloadTask> get _getTasks {
    final allTasks = TaskManager.instance.tasks;
    final tasks = _query.isEmpty
        ? allTasks
        : allTasks.where((task) => task.name.toLowerCase().contains(_query)).toList();
    final sortMode = _sortMode;
    final ascending = SettingsManager.instance.sortAscending;
    tasks.sort((left, right) {
      if (sortMode == TaskSortMode.size) {
        if (left.totalSize < 0 && right.totalSize >= 0) return 1;
        if (right.totalSize < 0 && left.totalSize >= 0) return -1;
      }
      final order = switch (sortMode) {
        TaskSortMode.name => left.name.toLowerCase().compareTo(right.name.toLowerCase()),
        TaskSortMode.size => left.totalSize.compareTo(right.totalSize),
        _ => left.createTime.compareTo(right.createTime),
      };
      if (order == 0) return right.createTime.compareTo(left.createTime);
      return ascending ? order : -order;
    });
    return tasks.where(_selectedFilterEnum.matches).toList();
  }

  DownloadTask? _inspected;

  @override
  Widget build(BuildContext context) {
    final tasks = _getTasks;
    if (widget.desktop) return _desktop(context, tasks);
    final safeArea = MediaQuery.paddingOf(context);
    final backgroundColor = CupertinoColors.systemBackground.resolveFrom(context);
    final appBar = _buildNavigationBar(context, tasks);
    final optBar = _buildBottomOperationBar(context);
    final btmBar = widget.bottomBar;
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final PreferredSizeWidget? activeBtmBar = keyboardVisible ? null : (_isSelectMode ? optBar : btmBar);
    final bottomBarHeight = activeBtmBar?.preferredSize.height ?? 0.0;
    return PopScope(
      canPop: !_isSelectMode && !_isSearching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_isSelectMode) {
          _exitSelectMode();
        } else if (_isSearching) {
          _closeSearch();
        }
      },
      child: GlassScaffold(
        appBar: appBar,
        bottomBarHeight: bottomBarHeight,
        bottomBar: activeBtmBar,
        backgroundColor: backgroundColor,
        resizeToAvoidBottomInset: true,
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: SizedBox(height: safeArea.top + appBar.preferredSize.height + 8)),
            _buildTaskSliver(context, tasks, bottomBarHeight),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    TaskManager.instance.removeListener(_onTasksChanged);
    _transferTimer?.cancel();
    _transfer.dispose();
    _searchFocus.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    TaskManager.instance.addListener(_onTasksChanged);
    _refreshTransferRates();
    unawaited(_refreshFreeSpace());
    _transferTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _refreshTransferRates();
      if (timer.tick % 30 == 0) unawaited(_refreshFreeSpace());
    });
  }

  Future<void> _addDownload() async {
    await (SettingsManager.instance.isDesktop ? AddTaskDialog.show(context) : AddTaskPopup.show(context));
  }

  /// 任务列表页
  Widget _buildTaskSliver(BuildContext context, List<DownloadTask> tasks, double bottomBarHeight) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return SliverPadding(
      padding: EdgeInsets.only(bottom: bottom + bottomBarHeight + 16),
      sliver: SliverList.builder(
        itemCount: tasks.length,
        itemBuilder: (context, index) {
          final DownloadTask task = tasks[index];
          return ListenableBuilder(
            key: ValueKey(task.key),
            listenable: task,
            builder: (context, _) => _buildTaskItem(context, task),
          );
        },
      ),
    );
  }

  /// 选择模式 底部任务操作栏
  PreferredSizeWidget _buildBottomOperationBar(BuildContext context) {
    final tabBar = widget.bottomBar;
    final pause = _selectedTasks.any((task) => _canOperateTask(task, _TaskOperation.pause));
    final colors = AppColors(context);
    TextStyle operationTS = TextStyle(fontSize: 14, fontWeight: FontWeight.bold);
    final height = tabBar?.barHeight ?? 64.0;
    final verticalPadding = tabBar?.verticalPadding ?? 20.0;
    return PreferredSize(
      preferredSize: Size.fromHeight(height + 2 * verticalPadding),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: tabBar?.horizontalPadding ?? 20, vertical: verticalPadding),
        child: GlassContainer(
          height: height,
          shape: LiquidRoundedRectangle(borderRadius: tabBar?.barBorderRadius ?? 32),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  _operateTasks(
                    _selectedTasks.toSet(),
                    pause ? _TaskOperation.pause : _TaskOperation.resume,
                    exitSelection: true,
                  );
                },
                child: Text(pause ? '暂停所选' : '继续所选', style: operationTS.copyWith(color: colors.action)),
              ),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  _deleteTasks(_selectedTasks.toSet());
                },
                child: Text('删除所选', style: operationTS.copyWith(color: colors.destructive)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _refreshTransferRates() {
    var count = 0;
    var resolving = 0;
    var download = 0;
    var upload = 0;
    var remaining = 0;
    for (final task in TaskManager.instance.tasks) {
      if (task.taskStatus == TaskStatus.resolving) resolving++;
      if (task.taskStatus != TaskStatus.downloading) continue;
      count++;
      if (widget.desktop && remaining >= 0) {
        // 任一任务大小未知时，不用局部数据估算整体剩余时间。
        remaining = task.totalSize <= 0 || task.totalDone < 0
            ? -1
            : remaining + (task.totalSize - task.totalDone).clamp(0, task.totalSize);
      }
      if (task.downloadRate > 0) download += task.downloadRate;
      if (task.uploadRate > 0) upload += task.uploadRate;
    }
    _transfer.value = (
      count: count,
      resolving: resolving,
      download: download,
      upload: upload,
      remaining: resolving > 0 ? -1 : remaining,
      free: _transfer.value.free,
    );
  }

  Future<void> _refreshFreeSpace() async {
    final path = SettingsManager.instance.effectiveDownloadPath;
    if (path.isEmpty) return;
    final int? free;
    try {
      free = await _storageChannel.invokeMethod<int>('availableBytes', path);
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    if (!mounted || path != SettingsManager.instance.effectiveDownloadPath) return;
    final current = _transfer.value;
    _transfer.value = (
      count: current.count,
      resolving: current.resolving,
      download: current.download,
      upload: current.upload,
      remaining: current.remaining,
      free: free,
    );
  }

  /// 任务状态
  Widget _buildTaskSummary(BuildContext context) {
    final colors = AppColors(context);
    return GlassContainer(
      shape: const LiquidRoundedRectangle(borderRadius: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ValueListenableBuilder(
        valueListenable: _transfer,
        builder: (context, value, _) {
          final active = value.count > 0 || value.resolving > 0;
          final status = switch ((value.count, value.resolving)) {
            (0, 0) => '暂无传输任务',
            (0, final resolving) => '$resolving 个任务正在解析',
            (final downloading, 0) => '$downloading 个任务正在传输',
            (final downloading, final resolving) => '$downloading 个传输中 · $resolving 个解析中',
          };
          final statusColor = active ? colors.success : colors.secondary;
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 4,
            children: [
              Row(
                spacing: 6,
                children: [
                  Expanded(
                    child: Text(
                      '●  $status',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: statusColor, fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              DefaultTextStyle(
                style: TextStyle(color: colors.secondary, fontSize: 12, fontWeight: FontWeight.normal),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Text(
                        '↓ ${value.count > 0 ? FormatUtil.speed(value.download) : '--'}   ↑ ${value.count > 0 ? FormatUtil.speed(value.upload) : '--'}',
                      ),
                    ),
                    if (value.free case final int bytes) Text('${FormatUtil.size(bytes)} 可用'),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  // 顶部导航栏
  GlassAppBar _buildNavigationBar(BuildContext context, List<DownloadTask> tasks) {
    final selectableTasks = tasks.where((task) => task.taskStatus != TaskStatus.deleting);
    final bool hasTasks = selectableTasks.isNotEmpty;
    final bool allSelected = hasTasks && selectableTasks.every(_selectedTasks.contains);
    final allTasks = TaskManager.instance.tasks;
    final scaler = MediaQuery.textScalerOf(context);
    final filterHeight = 40.0 + scaler.scale(14);
    final summaryHeight = 36.0 + scaler.scale(14) * 2.8;
    final bottomHeight = summaryHeight + filterHeight + 8;
    return GlassAppBar(
      centerTitle: false,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(bottomHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: summaryHeight, child: _buildTaskSummary(context)),
              SizedBox(height: filterHeight, child: _buildOperationBar()),
            ],
          ),
        ),
      ),
      actions: [
        if (_isSelectMode) ...[
          // 选择模式  已选n项 + 全选/取消全选 + 退出
          Expanded(
            child: Text(
              '已选 ${_selectedTasks.length} 项',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
            ),
          ),
          GlassButton.custom(
            height: 44,
            shape: const LiquidRoundedRectangle(borderRadius: 22),
            enabled: hasTasks,
            onTap: () {
              HapticFeedback.selectionClick();
              if (allSelected) {
                setState(() => _selectedTasks.removeAll(tasks));
              } else {
                _selectAll();
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(allSelected ? '取消全选' : '全选'),
            ),
          ),
          GlassIconButton(icon: const Icon(CupertinoIcons.xmark), semanticLabel: '退出选择模式', onPressed: _exitSelectMode),
        ] else if (_isSearching) ...[
          // 搜索模式 搜索任务 + 退出
          Expanded(
            child: GlassSearchBar(
              controller: _searchController,
              focusNode: _searchFocus,
              placeholder: '搜索任务',
              placeholderStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.normal),
              onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
              onSubmitted: (_) => _searchFocus.unfocus(),
            ),
          ),
          GlassIconButton(icon: const Icon(CupertinoIcons.xmark), semanticLabel: '关闭搜索', onPressed: _closeSearch),
        ] else ...[
          // 普通模式 下载 + 添加任务/更多
          Expanded(
            child: Text(
              '下载',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
            ),
          ),
          GlassIconButton(icon: const Icon(CupertinoIcons.search), semanticLabel: '搜索任务', onPressed: _openSearch),
          GlassButtonGroup.icons(
            items: [
              GlassButtonGroupItem(icon: const Icon(CupertinoIcons.add), label: '添加下载', onTap: _addDownload),
              GlassButtonGroupItem.menu(
                icon: const Icon(CupertinoIcons.ellipsis),
                label: '更多操作',
                menuItems: [
                  GlassMenuItem(
                    icon: const Icon(CupertinoIcons.checkmark_alt_circle),
                    title: '选择',
                    enabled: hasTasks,
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      _enterSelectMode(null);
                    },
                  ),
                  const GlassMenuDivider(),
                  GlassMenuItem(
                    icon: const Icon(CupertinoIcons.play_circle),
                    title: '全部继续',
                    enabled: allTasks.any((task) => _canOperateTask(task, _TaskOperation.resume)),
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      _operateTasks(TaskManager.instance.tasks.toSet(), _TaskOperation.resume);
                    },
                  ),
                  GlassMenuItem(
                    icon: const Icon(CupertinoIcons.pause_circle),
                    title: '全部暂停',
                    enabled: allTasks.any((task) => _canOperateTask(task, _TaskOperation.pause)),
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      _operateTasks(TaskManager.instance.tasks.toSet(), _TaskOperation.pause);
                    },
                  ),
                  const GlassMenuDivider(),
                  for (final mode in _sortOptions) _buildSortMenuItem(mode),
                ],
              ),
            ],
          ),
        ],
      ],
    );
  }

  GlassMenuItem _buildSortMenuItem(TaskSortMode mode) {
    final settings = SettingsManager.instance;
    final selected = mode == _sortMode;
    final ascending = settings.sortAscending;
    final title = switch (mode) {
      TaskSortMode.name => '任务名',
      TaskSortMode.size => '任务大小',
      _ => mode.description,
    };
    return sortMenuItem(
      desktop: widget.desktop,
      title: widget.desktop ? mode.desktopLabel : title,
      selected: selected,
      ascending: ascending,
      onChanged: (next) => setState(() {
        settings.sortMode = mode;
        settings.sortAscending = next;
      }),
    );
  }

  void _updateDesktop(VoidCallback update) => setState(update);

  void _openSearch() {
    setState(() => _isSearching = true);
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    _searchFocus.unfocus();
    _searchController.clear();
    setState(() {
      _isSearching = false;
      _query = '';
    });
  }

  /// 操作栏 - 过滤器
  Widget _buildOperationBar() => Align(
    alignment: AlignmentDirectional.centerStart,
    child: GlassSegmentedControl.scrollable(
      height: 36,
      borderRadius: 8,
      selectedTextStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
      unselectedTextStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      labelPadding: const EdgeInsets.symmetric(horizontal: 12),
      segments: [for (final filter in DownloadFilterEnum.values) GlassSegment(label: filter.text)],
      selectedIndex: _selectedFilterEnum.index,
      onSegmentSelected: (index) {
        setState(() => _selectedFilterEnum = DownloadFilterEnum.values[index]);
      },
    ),
  );

  /// 任务列表项
  Widget _buildTaskItem(BuildContext context, DownloadTask task) {
    final AppColors colors = AppColors(context);
    final String iconKind = task.isDirectory ? 'folder' : FileIcon.kindForExtension(task.extension);
    final bool selected = _isSelectMode && _selectedTasks.contains(task);
    final trailing = _buildTaskTrailing(context, task);
    return Container(
      color: selected ? CupertinoColors.systemFill.resolveFrom(context) : null,
      child: GlassListTile(
        semanticsChecked: _isSelectMode && task.taskStatus != TaskStatus.deleting ? selected : null,
        allowsFullSwipe: false,
        trailingSwipeActions: _isSelectMode || !_canDeleteTask(task)
            ? null
            : [
                GlassSwipeAction(
                  icon: const Icon(CupertinoIcons.trash),
                  isDestructive: true,
                  onTap: () => _deleteTasks({task}),
                ),
              ],
        onTap: () {
          if (_isSelectMode) {
            _enterSelectMode(task);
          } else {
            Navigator.of(context).push(CupertinoPageRoute(builder: (_) => DownloadDetailPage(task: task)));
          }
        },
        onLongPress: _isSelectMode || task.taskStatus == TaskStatus.deleting
            ? null
            : () {
                HapticFeedback.mediumImpact();
                _enterSelectMode(task);
              },
        contentPadding: const EdgeInsets.only(left: 16, top: 10, right: 11, bottom: 10),
        // 任务图标
        leading: FileIcon.build(iconKind, colors, size: 36),
        // 任务名称
        title: Text(
          task.name,
          maxLines: 1,
          softWrap: true,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 5,
            children: [
              // 进度条
              if (!task.isCompleted)
                GlassProgressIndicator.linear(
                  minWidth: 0,
                  backgroundColor: colors.mutedSurface,
                  color: task.taskStatus == TaskStatus.downloading
                      ? CupertinoColors.systemBlue.resolveFrom(context)
                      : CupertinoColors.inactiveGray.resolveFrom(context),
                  value: task.progress.isFinite ? task.progress.clamp(0.0, 1.0) : 0,
                ),
              // 任务信息
              TaskStatusRow(
                status: task.taskStatus,
                size: FormatUtil.size(task.totalSize),
                downloadRate: task.taskStatus == TaskStatus.downloading ? task.downloadRate : null,
                percent: task.taskStatus == TaskStatus.paused ? task.progressPercent : '',
              ),
            ],
          ),
        ),
        trailing: trailing,
      ),
    );
  }

  /// 任务列表项-尾部操作
  Widget? _buildTaskTrailing(BuildContext context, DownloadTask task) {
    if (task.taskStatus == TaskStatus.deleting) return const SizedBox.square(dimension: 44);
    if (_isSelectMode) {
      return SizedBox.square(
        dimension: 44,
        child: Center(
          child: ListSelectionIcon(
            value: _selectedTasks.contains(task),
            activeColor: CupertinoColors.systemBlue.resolveFrom(context),
          ),
        ),
      );
    }
    final pause = task.taskStatus == TaskStatus.downloading;
    if (pause || task.taskStatus == TaskStatus.paused) {
      return CupertinoButton(
        minimumSize: const Size.square(44),
        padding: EdgeInsets.zero,
        onPressed: pause ? () => _pauseTasks({task}) : () => _resumeTasks({task}),
        child: Icon(
          pause ? CupertinoIcons.pause_circle : CupertinoIcons.play_circle,
          size: 26,
          semanticLabel: pause ? '暂停' : '继续',
        ),
      );
    }
    // 等待
    if (task.taskStatus == TaskStatus.queued) {
      return SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: Icon(CupertinoIcons.clock, size: 26, color: CupertinoColors.systemGrey.resolveFrom(context)),
        ),
      );
    }

    // 解析
    if (task.taskStatus == TaskStatus.resolving) {
      return SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: CupertinoActivityIndicator(radius: 11, color: CupertinoColors.systemGrey.resolveFrom(context)),
        ),
      );
    }
    return SizedBox(width: 44, height: 44);
  }

  bool _canDeleteTask(DownloadTask task) {
    final key = task.key;
    return task.taskStatus != TaskStatus.deleting &&
        key != null &&
        key.keyType != kKeyTypeLocal &&
        !_pendingActions.contains(task);
  }

  Future<void> _deleteTasks(Set<DownloadTask> tasks) async {
    if (tasks.isEmpty) {
      if (_isSelectMode) _exitSelectMode();
      return;
    }
    final eligible = tasks.where(_canDeleteTask).toSet();
    if (eligible.isEmpty) return;
    final deleteFiles = widget.desktop
        ? await confirmDesktopTaskDeletion(context, eligible.length, eligible.first.name)
        : await confirmTaskDeletion(context, eligible.length);
    if (deleteFiles != null && mounted) {
      await _operateTasks(eligible, _TaskOperation.delete, deleteFiles: deleteFiles, exitSelection: true);
    }
  }

  /// 进入选择模式
  void _enterSelectMode(DownloadTask? task) {
    if (task?.taskStatus == TaskStatus.deleting) return;
    _searchFocus.unfocus();
    if (_isSelectMode && task != null) HapticFeedback.selectionClick();
    setState(() {
      _isSelectMode = true;
      if (task == null) return;
      if (_selectedTasks.contains(task)) {
        _selectedTasks.remove(task);
      } else {
        _selectedTasks.add(task);
      }
    });
  }

  /// 退出选择模式
  void _exitSelectMode() {
    setState(() {
      _isSelectMode = false;
      _selectedTasks.clear();
    });
  }

  void _onTasksChanged() {
    if (mounted) {
      _refreshTransferRates();
      setState(() {
        _selectedTasks.removeWhere((task) => task.taskStatus == TaskStatus.deleting);
      });
    }
  }

  bool _canOperateTask(DownloadTask task, _TaskOperation operation) {
    final key = task.key;
    if (_pendingActions.contains(task) || key == null || key.keyType == kKeyTypeLocal) return false;
    return switch (operation) {
      _TaskOperation.pause => switch (task.taskStatus) {
        TaskStatus.downloading || TaskStatus.queued || TaskStatus.resolving => true,
        _ => false,
      },
      _TaskOperation.resume => task.taskStatus == TaskStatus.paused || task.taskStatus == TaskStatus.fail,
      _TaskOperation.delete => task.taskStatus != TaskStatus.deleting,
    };
  }

  Future<void> _operateTasks(
    Set<DownloadTask> tasks,
    _TaskOperation operation, {
    bool deleteFiles = false,
    bool exitSelection = false,
  }) async {
    if (operation == _TaskOperation.resume && tasks.any((task) => _canOperateTask(task, operation))) {
      if (!await confirmMobileDownload(context) || !mounted) return;
    }
    final errors = <String>[];
    // 固定快照，避免回调或选择状态变化影响当前批次。
    for (final task in tasks.toList()) {
      if (!mounted) break;
      if (!_canOperateTask(task, operation)) continue;
      setState(() => _pendingActions.add(task));
      try {
        final DownloadTaskHandler handler = DownloadTaskHandler.instance;
        final String? error = await switch (operation) {
          _TaskOperation.pause => handler.pauseTask(task),
          _TaskOperation.resume => handler.resumeTask(task),
          _TaskOperation.delete => handler.deleteTask(task, deleteFiles: deleteFiles),
        };
        if (error != null) {
          errors.add('${task.name}：$error');
        } else if (operation == _TaskOperation.delete && mounted) {
          setState(() => _selectedTasks.remove(task));
        }
      } catch (error) {
        errors.add('${task.name}：$error');
      } finally {
        if (mounted) setState(() => _pendingActions.remove(task));
      }
    }
    // if (exitSelection && mounted && _isSelectMode) _exitSelectMode();
    if (errors.isNotEmpty && mounted) {
      await showCupertinoDialog<void>(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: const Text('部分任务操作失败'),
          content: Text(errors.join('\n')),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('好'))],
        ),
      );
    }
  }

  Future<void> _pauseTasks(Set<DownloadTask> tasks) => _operateTasks(tasks, _TaskOperation.pause);

  Future<void> _resumeTasks(Set<DownloadTask> tasks) => _operateTasks(tasks, _TaskOperation.resume);

  /// 全选
  void _selectAll() {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedTasks.addAll(_getTasks.where((task) => task.taskStatus != TaskStatus.deleting));
    });
  }
}

enum _TaskOperation { pause, resume, delete }
