import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:download_app/utils/file_icon.dart';
import 'package:download_app/utils/format_util.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import 'components/add_task_dialog.dart';
import 'components/add_task_popup.dart';
import 'components/delete_tasks_dialog.dart';
import 'components/list_selection_checkbox.dart';
import 'components/sort_menu_item.dart';
import 'components/mobile_download_confirmation.dart';
import 'components/task_status_row.dart';
import 'diagnostics/render_diagnostics.dart';
import 'download_detail_page.dart';
import 'download_space.dart';
import 'download_task.dart';
import 'engine/download_task_handler.dart';
import 'engine/download_engine_binding.dart' show DownloadEngineBinding;
import 'pages/desktop/feedback.dart';
import 'pages/desktop/action_button.dart';
import 'pages/desktop/delete_tasks_dialog.dart';
import 'pages/desktop/desktop_drawer.dart';
import 'pages/desktop/disk_icon.dart';
import 'pages/desktop/hover_row.dart';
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

String _transferStatus(int count, int resolving) => switch ((count, resolving)) {
  (0, 0) => '暂无传输任务',
  (0, final resolving) => '$resolving 个任务正在解析',
  (final downloading, 0) => '$downloading 个任务正在传输',
  (final downloading, final resolving) => '$downloading 个传输中 · $resolving 个解析中',
};

class _DownloadCompactPageState extends State<DownloadCompactPage> {
  DownloadFilterEnum _selectedFilterEnum = DownloadFilterEnum.all;
  bool _isSelectMode = false;
  bool _isSearching = false;
  String _query = '';
  final _scroll = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();

  final _transfer = ValueNotifier((
    count: 0,
    resolving: 0,
    download: 0,
    upload: 0,
    remaining: 0,
    space: DownloadSpace.current.value,
  ));
  bool _summaryQueued = false;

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
    final backgroundColor = AppColors(context).page;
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
        edgeStyle: GlassScrollEdgeStyle.blur,
        appBar: appBar,
        bottomBarHeight: bottomBarHeight,
        bottomBar: activeBtmBar,
        backgroundColor: backgroundColor,
        resizeToAvoidBottomInset: true,
        body: CustomScrollView(
          key: const PageStorageKey('download-tasks'),
          controller: _scroll,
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
    DownloadSpace.current.removeListener(_refreshTransferRates);
    TaskManager.instance.transferRevision.removeListener(_queueSummary);
    _transfer.dispose();
    _scroll.dispose();
    _searchFocus.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    TaskManager.instance.addListener(_onTasksChanged);
    DownloadSpace.current.addListener(_refreshTransferRates);
    _refreshTransferRates();
    TaskManager.instance.transferRevision.addListener(_queueSummary);
  }

  Future<void> _addDownload(GlassMorphAnchor? anchor) async {
    if (SettingsManager.instance.isDesktop) {
      await AddTaskDialog.show(context);
    } else {
      await AddTaskPopup.show(context, anchor: anchor);
    }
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
          return KeyedSubtree(key: ValueKey(task.key), child: _buildTaskItem(context, task));
        },
      ),
    );
  }

  /// 选择模式 底部任务操作栏
  PreferredSizeWidget _buildBottomOperationBar(BuildContext context) {
    final tabBar = widget.bottomBar;
    final pause = _selectedTasks.any((task) => _canOperateTask(task, _TaskOperation.pause));
    final enabled = pause || _selectedTasks.any((task) => _canOperateTask(task, _TaskOperation.resume));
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
                onPressed: !enabled
                    ? null
                    : () {
                        HapticFeedback.mediumImpact();
                        _operateTasks(
                          _selectedTasks.toSet(),
                          pause ? _TaskOperation.pause : _TaskOperation.resume,
                          exitSelection: true,
                        );
                      },
                child: Text(
                  pause ? '暂停所选' : '继续所选',
                  style: operationTS.copyWith(color: enabled ? colors.actionLabel : colors.disabled),
                ),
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

  // 同一批事件只汇总一次。没有任务变化时不扫描列表。
  void _queueSummary() {
    if (_summaryQueued) return;
    _summaryQueued = true;
    scheduleMicrotask(() {
      _summaryQueued = false;
      if (mounted) _refreshTransferRates();
    });
  }

  void _refreshTransferRates() {
    var count = 0;
    var resolving = 0;
    var download = 0;
    var upload = 0;
    var remaining = 0;
    for (final task in TaskManager.instance.tasks) {
      if (task.taskStatus == TaskStatus.resolving) resolving++;
      // BT、ED2K 下载完成后仍可上传。只计入传输数量和上传速率，不影响下载剩余时间。
      if (task.isCompleted && task.canShare && task.uploadRate > 0) {
        count++;
        upload += task.uploadRate;
      }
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
      space: DownloadSpace.current.value,
    );
  }

  /// 任务状态
  Widget _buildTaskSummary(BuildContext context) {
    final colors = AppColors(context);
    return GlassContainer(
      shape: const LiquidRoundedRectangle(borderRadius: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: RepaintBoundary(
        child: ValueListenableBuilder(
          valueListenable: _transfer,
          builder: (context, value, _) {
            final active = value.count > 0 || value.resolving > 0;
            final status = _transferStatus(value.count, value.resolving);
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
                      if (value.space.bytes case final int bytes) Text('${FormatUtil.size(bytes)} 可用'),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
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
    const padding = EdgeInsets.symmetric(horizontal: 16);
    final bottom = PreferredSize(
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
    );
    // 搜索框需要独占整行并保持焦点。退出多选时回到之前的搜索结果。
    if (_isSearching && !_isSelectMode) {
      return GlassAppBar(
        scrollController: _scroll,
        padding: padding,
        bottom: bottom,
        actions: [
          Expanded(
            child: GlassSearchBar(
              controller: _searchController,
              focusNode: _searchFocus,
              showsCancelButton: true,
              cancelButtonAlwaysVisible: true,
              cancelButtonSemanticLabel: '关闭搜索',
              onCancel: _closeSearch,
              placeholder: '搜索任务',
              placeholderStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.normal),
              onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
              onSubmitted: (_) => _searchFocus.unfocus(),
            ),
          ),
        ],
      );
    }

    return GlassAppBar.pinned(
      scrollController: _scroll,
      backButton: false,
      centerTitle: false,
      padding: padding,
      bottom: bottom,
      title: Text(
        _isSelectMode ? '已选 ${_selectedTasks.length} 项' : '下载',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: _isSelectMode ? 26 : 28, fontWeight: FontWeight.bold),
      ),
      actions: [
        if (_isSelectMode) ...[
          GlassBarItem.text(
            id: 'select-all',
            title: allSelected ? '取消全选' : '全选',
            background: GlassBarItemBackground.separate,
            enabled: hasTasks,
            onTap: () {
              HapticFeedback.selectionClick();
              if (allSelected) {
                setState(() => _selectedTasks.removeAll(tasks));
              } else {
                _selectAll();
              }
            },
          ),
          GlassBarItem.icon(
            icon: const Icon(CupertinoIcons.xmark),
            label: '退出选择模式',
            visibilityPriority: GlassBarItemVisibilityPriority.high,
            onTap: _exitSelectMode,
          ),
        ] else ...[
          GlassBarItem.icon(
            icon: const Icon(CupertinoIcons.search),
            label: '搜索任务',
            background: GlassBarItemBackground.separate,
            onTap: _openSearch,
          ),
          GlassBarItem.sheet(
            icon: const Icon(CupertinoIcons.add),
            label: '添加下载',
            visibilityPriority: GlassBarItemVisibilityPriority.high,
            onPresent: _addDownload,
          ),
          GlassBarItem.menu(
            icon: const Icon(CupertinoIcons.ellipsis),
            label: '更多操作',
            visibilityPriority: GlassBarItemVisibilityPriority.low,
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
      onChanged: (next) {
        setState(() {
          settings.sortMode = mode;
          settings.sortAscending = next;
        });
      },
    );
  }

  void _updateDesktop(VoidCallback update) => setState(update);

  void _openSearch() {
    setState(() => _isSearching = true);
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    // 系统返回也会进这里，搜索栏自身的取消按钮已经清空了输入。
    if (_searchController.text.isNotEmpty) _searchController.clear();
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
      color: selected ? colors.selectedRowFill : null,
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
        // 只刷新可见数值。上传速率、历史采样等变化不需要重绘任务行。
        subtitle: ChangeNotifierProvider.value(
          value: task,
          child: RepaintBoundary(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Builder(builder: _taskProgress),
                Builder(builder: _taskStatus),
              ],
            ),
          ),
        ),
        trailing: trailing,
      ),
    );
  }

  Widget _taskProgress(BuildContext context) {
    final (progress, status) = context.select(
      (DownloadTask task) => (FormatUtil.taskFraction(task.progress), task.taskStatus),
    );
    if (status == TaskStatus.completed) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Semantics(
        label: '下载进度',
        value: progress == null ? '未知' : FormatUtil.taskProgress(progress),
        excludeSemantics: true,
        child: CupertinoLinearActivityIndicator(
          height: 4,
          progress: progress ?? 0,
          color: AppColors(context).progressColor(status),
        ),
      ),
    );
  }

  Widget _taskStatus(BuildContext context) {
    final (status, size, rate, percent, hint) = context.select(
      (DownloadTask task) => (
        task.taskStatus,
        task.totalSize,
        task.isDownloading ? task.downloadRate : null,
        task.canResume ? task.progressPercent : '',
        task.statusDescription(task.taskStatus, null),
      ),
    );
    return TaskStatusRow(
      status: status,
      statusHint: hint,
      size: FormatUtil.size(size),
      downloadRate: rate,
      percent: percent,
    );
  }

  /// 任务列表项-尾部操作
  Widget? _buildTaskTrailing(BuildContext context, DownloadTask task) {
    if (task.taskStatus == TaskStatus.deleting) return const SizedBox.square(dimension: 44);
    if (_isSelectMode) {
      return SizedBox.square(
        dimension: 44,
        child: Center(
          child: ListSelectionIcon(value: _selectedTasks.contains(task), activeColor: AppColors(context).action),
        ),
      );
    }
    final pause = task.taskStatus == TaskStatus.downloading;
    if (pause || _canOperateTask(task, _TaskOperation.resume)) {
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
        child: Center(child: Icon(CupertinoIcons.clock, size: 26, color: AppColors(context).secondary)),
      );
    }

    // 解析
    if (task.taskStatus == TaskStatus.resolving) {
      return SizedBox(
        width: 44,
        height: 44,
        child: Center(child: CupertinoActivityIndicator(radius: 11, color: AppColors(context).secondary)),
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
    if (eligible.isEmpty || !mounted) return;
    final deleteFiles = widget.desktop
        ? await confirmDesktopTaskDeletion(context, eligible.length)
        : await confirmTaskDeletion(context, eligible.length);
    if (deleteFiles == null || !mounted) return;
    await _operateTasks(eligible, _TaskOperation.delete, deleteFiles: deleteFiles, exitSelection: true);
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
        _selectedTasks.removeWhere((task) {
          final key = task.key;
          return task.taskStatus == TaskStatus.deleting || key == null || TaskManager.instance[key] != task;
        });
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
      _TaskOperation.resume => task.canResume,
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
    if (errors.isNotEmpty && mounted) {
      if (widget.desktop) {
        final action = switch (operation) {
          _TaskOperation.delete => '删除',
          _TaskOperation.resume => '继续',
          _TaskOperation.pause => '暂停',
        };
        desktopError(context, '${errors.length} 项任务$action失败', errors.take(5).join('\n'));
        return;
      }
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
