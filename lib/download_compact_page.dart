import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/utils/file_icon.dart';
import 'package:download_app/utils/format_util.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'components/add_task_dialog.dart';
import 'components/add_task_popup.dart';
import 'components/delete_tasks_dialog.dart';
import 'components/middle_ellipsis_text.dart';
import 'components/task_status_row.dart';
import 'download_detail_page.dart';
import 'download_task.dart';
import 'engine/download_task_handler.dart';
import 'task_manager.dart';
import 'task_status.dart';
import 'utils/app_colors.dart';

class DownloadCompactPage extends StatefulWidget {
  final ValueNotifier<bool>? isBottomBarHidden;

  final GlassTabBar? bottomBar;

  const DownloadCompactPage({super.key, this.isBottomBarHidden, this.bottomBar});

  @override
  State<StatefulWidget> createState() => _DownloadCompactPageState();
}

enum DownloadFilterEnum {
  all('全部'),
  downloading('下载中'),
  completed('已完成');

  final String text;

  const DownloadFilterEnum(this.text);
}

class _DownloadCompactPageState extends State<DownloadCompactPage> {
  static const double _taskRowInset = 16;
  static const double _taskLeadingSize = 36;
  static const double _taskLeadingGap = 8;
  static const double _taskTrailingSize = 44;

  static const double _taskTrailingIconSize = 22;
  DownloadFilterEnum _selectedFilterEnum = DownloadFilterEnum.all;
  bool _isSelectMode = false;
  String _query = '';

  final Set<DownloadTask> _pendingActions = {};

  DownloadTask? _pressedTask;

  final Set<DownloadTask> _selectedTasks = {};

  List<DownloadTask> get _getTasks {
    final allTasks = TaskManager.instance.tasks;
    final tasks = _query.isEmpty
        ? allTasks
        : allTasks.where((task) => task.name.toLowerCase().contains(_query)).toList();
    switch (_selectedFilterEnum) {
      case DownloadFilterEnum.all:
        return tasks;
      case DownloadFilterEnum.downloading:
        return tasks.where((task) => task.taskStatus == TaskStatus.downloading).toList();
      case DownloadFilterEnum.completed:
        return tasks.where((task) => task.taskStatus == TaskStatus.completed).toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tasks = _getTasks;
    final safeArea = MediaQuery.paddingOf(context);
    final appBar = _buildNavigationBar(context, tasks);
    return PopScope(
      canPop: !_isSelectMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isSelectMode) _exitSelectMode();
      },
      child: GlassScaffold(
        appBar: appBar,
        bottomBar: widget.bottomBar,
        backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
        resizeToAvoidBottomInset: true,
        body: Stack(
          children: [
            CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: safeArea.top + appBar.preferredSize.height + 8)),
                _buildTaskSliver(context, tasks),
              ],
            ),
            if (_isSelectMode)
              Positioned.fill(
                bottom: safeArea.bottom,
                child: Stack(children: [_buildBottomOperationBar(context)]),
              ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    TaskManager.instance.removeListener(_onTasksChanged);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    TaskManager.instance.addListener(_onTasksChanged);
  }

  Future<void> _addDownload() async {
    await switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => AddTaskDialog.show(context),
      _ => AddTaskPopup.show(context),
    };
  }

  /// 任务列表页
  Widget _buildTaskSliver(BuildContext context, List<DownloadTask> tasks) {
    final textScale = MediaQuery.textScalerOf(context).scale(13) / 13;
    final listToBottom = _isSelectMode ? 100.0 + 32 * textScale : 16.0;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final tabHeight = widget.bottomBar?.preferredSize.height ?? 0;
    return SliverPadding(
      padding: EdgeInsets.only(bottom: bottom + tabHeight + listToBottom),
      sliver: SliverList.builder(
        itemCount: tasks.length,
        itemBuilder: (context, index) {
          final DownloadTask task = tasks[index];
          return ListenableBuilder(
            key: ValueKey(task.key),
            listenable: task,
            builder: (context, _) => _buildTaskItem(context, task, showBottomBorder: index < tasks.length - 1),
          );
        },
      ),
    );
  }

  /// 底部操作栏 选择模式时展示（暂停、继续、删除）
  Widget _buildBottomOperationBar(BuildContext context) {
    return Positioned(
      left: 16,
      right: 16,
      bottom: 12,
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: GlassContainer(
              height: 44,
              shape: const LiquidRoundedRectangle(borderRadius: 22),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('已选 ${_selectedTasks.length} 项', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          _operationButton(CupertinoIcons.pause_fill, '暂停', () {
            _operateTasks(_selectedTasks.toSet(), _TaskOperation.pause, exitSelection: true);
          }),
          _operationButton(CupertinoIcons.play_fill, '继续', () {
            _operateTasks(_selectedTasks.toSet(), _TaskOperation.resume, exitSelection: true);
          }),
          _operationButton(
            CupertinoIcons.trash,
            '删除',
            () => _deleteTasks(_selectedTasks.toSet()),
            color: AppColors(context).destructive,
          ),
        ],
      ),
    );
  }

  // 顶部导航栏
  GlassAppBar _buildNavigationBar(BuildContext context, List<DownloadTask> tasks) {
    final bool hasTasks = tasks.isNotEmpty;
    final bool allSelected = hasTasks && tasks.every(_selectedTasks.contains);
    final filterHeight = 40.0 + MediaQuery.textScalerOf(context).scale(14);
    return GlassAppBar(
      centerTitle: false,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(filterHeight),
        child: SizedBox(
          height: filterHeight,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _buildOperationBar()),
        ),
      ),
      actions: [
        Expanded(
          child: GlassSearchBar(
            placeholder: '搜索任务',
            onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
          ),
        ),
        if (_isSelectMode) ...[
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
          // 退出选择模式
          GlassIconButton(icon: Icon(CupertinoIcons.xmark), onPressed: _exitSelectMode),
        ] else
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
                  GlassMenuItem(
                    icon: const Icon(CupertinoIcons.play_circle),
                    title: '全部继续',
                    enabled: hasTasks,
                    onTap: () {},
                  ),
                  GlassMenuItem(
                    icon: const Icon(CupertinoIcons.pause_circle),
                    title: '全部暂停',
                    enabled: hasTasks,
                    onTap: () {},
                  ),
                ],
              ),
            ],
          ),
      ],
    );
  }

  /// 操作栏 - 过滤器
  Widget _buildOperationBar() => Align(
    alignment: AlignmentDirectional.centerStart,
    child: GlassSegmentedControl.scrollable(
      height: 36,
      labelPadding: const EdgeInsets.symmetric(horizontal: 12),
      segments: [for (final filter in DownloadFilterEnum.values) GlassSegment(label: filter.text)],
      selectedIndex: _selectedFilterEnum.index,
      onSegmentSelected: (index) {
        setState(() => _selectedFilterEnum = DownloadFilterEnum.values[index]);
      },
    ),
  );

  Widget _operationButton(IconData icon, String label, VoidCallback onPressed, {Color? color}) {
    return GlassIconButton(
      icon: Icon(icon),
      iconColor: color,
      semanticLabel: label,
      onPressed: () {
        HapticFeedback.mediumImpact();
        onPressed();
      },
    );
  }

  /// 任务列表项
  Widget _buildTaskItem(BuildContext context, DownloadTask task, {required bool showBottomBorder}) {
    final AppColors colors = AppColors(context);
    final String iconKind = task.isDirectory ? 'folder' : FileIcon.kindForExtension(task.extension);
    final bool selected = _isSelectMode && _selectedTasks.contains(task);
    final trailing = _buildTaskTrailing(context, task);
    return Container(
      color: selected ? CupertinoColors.systemFill.resolveFrom(context) : null,
      // foregroundDecoration: _pressedTask == task ? BoxDecoration(color: colors.pressedOverlay) : null,
      child: Stack(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressedTask = task),
            onTapUp: (_) => _clearTaskPress(task),
            onTapCancel: () => _clearTaskPress(task),
            onTap: () {
              if (_isSelectMode) {
                _enterSelectMode(task);
              } else {
                Navigator.of(context).push(CupertinoPageRoute(builder: (_) => DownloadDetailPage(task: task)));
              }
            },
            onLongPress: _isSelectMode
                ? null
                : () {
                    HapticFeedback.mediumImpact();
                    _enterSelectMode(task);
                  },
            child: CupertinoListTile(
              padding: const EdgeInsetsDirectional.fromSTEB(_taskRowInset, 8, _taskRowInset + _taskTrailingSize, 8),
              // 任务图标
              leading: Center(
                child: FaIcon(FileIcon.fontAwesome(iconKind), size: 36, color: colors.fileIconColor(iconKind)),
              ),
              // 任务名称
              title: MiddleEllipsisText(
                task.name,
                style: TextStyle(
                  color: CupertinoColors.label.resolveFrom(context),
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 1,
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    if (!task.isCompleted)
                      GlassProgressIndicator.linear(
                        minWidth: 0,
                        backgroundColor: colors.mutedSurface,
                        color: task.taskStatus == TaskStatus.downloading
                            ? CupertinoColors.systemBlue.resolveFrom(context)
                            : CupertinoColors.inactiveGray.resolveFrom(context),
                        value: task.progress.isFinite ? task.progress.clamp(0.0, 1.0) : 0,
                      ),
                    GlassButton.custom(
                      onTap: () {},
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        child: Text('● ${task.taskStatus.description}'),
                      ),
                    ),
                    TaskStatusRow(
                      status: task.taskStatus,
                      size: FormatUtil.size(task.totalSize),
                      downloadRate: task.taskStatus == TaskStatus.downloading ? task.downloadRate : null,
                      percent: task.taskStatus == TaskStatus.paused ? task.progressPercent : '',
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (showBottomBorder)
            PositionedDirectional(
              start: _taskRowInset + _taskLeadingSize,
              end: _taskRowInset / 2,
              bottom: 0,
              child: IgnorePointer(
                child: Container(
                  height: 0.5,
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: colors.separator, width: 0.5)),
                  ),
                ),
              ),
            ),
          if (trailing != null)
            PositionedDirectional(
              end: _taskRowInset,
              top: 0,
              bottom: 0,
              width: _taskTrailingSize,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {}, // 行尾空白也不参与详情导航。
                child: Center(child: trailing),
              ),
            ),
        ],
      ),
    );
  }

  /// 任务列表项-尾部操作
  Widget? _buildTaskTrailing(BuildContext context, DownloadTask task) {
    if (_isSelectMode) {
      // 选项框
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _enterSelectMode(task),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: FaIcon(
              size: 20,
              _selectedTasks.contains(task) ? FontAwesomeIcons.solidCircleCheck : FontAwesomeIcons.circle,
              color: _selectedTasks.contains(task)
                  ? CupertinoColors.systemBlue.resolveFrom(context)
                  : CupertinoColors.systemGrey.resolveFrom(context),
            ),
          ),
        ),
      );
    }
    // 暂停按钮
    if (task.taskStatus == TaskStatus.downloading) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _pauseTasks({task}),
        child: SizedBox(width: 44, height: 44, child: Center(child: Icon(CupertinoIcons.pause_circle, size: 26))),
      );
    }

    // 恢复按钮
    if (task.taskStatus == TaskStatus.paused) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _resumeTasks({task}),
        child: SizedBox(width: 44, height: 44, child: Center(child: Icon(CupertinoIcons.play_circle, size: 26))),
      );
    }

    return null;
  }

  void _clearTaskPress(DownloadTask task) {
    if (_pressedTask == task) setState(() => _pressedTask = null);
  }

  Future<void> _deleteTasks(Set<DownloadTask> tasks) async {
    if (tasks.isEmpty) {
      if (_isSelectMode) _exitSelectMode();
      return;
    }
    final Set<DownloadTask> eligible = tasks.where((task) {
      final TaskKey? key = task.key;
      return key != null && key.keyType != kKeyTypeLocal && !_pendingActions.contains(task);
    }).toSet();
    if (eligible.isEmpty) return;
    final deleteFiles = await confirmTaskDeletion(context, eligible.length);
    if (deleteFiles != null && mounted) {
      await _operateTasks(eligible, _TaskOperation.delete, deleteFiles: deleteFiles, exitSelection: true);
    }
  }

  /// 进入选择模式
  void _enterSelectMode(DownloadTask? task) {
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
    widget.isBottomBarHidden?.value = true;
  }

  /// 退出选择模式
  void _exitSelectMode() {
    setState(() {
      _isSelectMode = false;
      _selectedTasks.clear();
    });
    widget.isBottomBarHidden?.value = false;
  }

  void _onTasksChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _operateTasks(
    Set<DownloadTask> tasks,
    _TaskOperation operation, {
    bool deleteFiles = false,
    bool exitSelection = false,
  }) async {
    final errors = <String>[];
    // 固定快照，避免回调或选择状态变化影响当前批次。
    for (final task in tasks.toList()) {
      if (!mounted) break;
      if (_pendingActions.contains(task) || task.key == null || task.key?.keyType == kKeyTypeLocal) continue;
      final bool eligible = switch (operation) {
        _TaskOperation.pause => {
          TaskStatus.downloading,
          TaskStatus.queued,
          TaskStatus.resolving,
        }.contains(task.taskStatus),
        _TaskOperation.resume => {TaskStatus.paused, TaskStatus.fail}.contains(task.taskStatus),
        _TaskOperation.delete => true,
      };
      if (!eligible) continue;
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
    if (exitSelection && mounted && _isSelectMode) _exitSelectMode();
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
      _selectedTasks.addAll(_getTasks);
    });
  }
}

enum _TaskOperation { pause, resume, delete }
