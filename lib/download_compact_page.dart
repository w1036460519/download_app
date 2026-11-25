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
import 'components/list_search_bar.dart';
import 'components/list_selection_checkbox.dart';
import 'components/middle_ellipsis_text.dart';
import 'components/selection_mode_button.dart';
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
  static const double _taskTrailingSize = 44;

  static const double _taskTrailingIconSize = 25;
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
            builder: (context, _) => _buildTaskItem(context, task),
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
      child: Center(
        child: GlassButtonGroup.icons(
          borderRadius: GlassDefaults.capsuleRadius,
          itemPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          items: [
            _operationItem(CupertinoIcons.pause_circle, '暂停', () {
              _operateTasks(_selectedTasks.toSet(), _TaskOperation.pause, exitSelection: true);
            }),
            _operationItem(CupertinoIcons.play_circle, '继续', () {
              _operateTasks(_selectedTasks.toSet(), _TaskOperation.resume, exitSelection: true);
            }),
            _operationItem(
              CupertinoIcons.trash,
              '删除',
              () => _deleteTasks(_selectedTasks.toSet()),
              color: AppColors(context).destructive,
            ),
          ],
        ),
      ),
    );
  }

  // 顶部导航栏
  GlassAppBar _buildNavigationBar(BuildContext context, List<DownloadTask> tasks) {
    final bool hasTasks = tasks.isNotEmpty;
    final filterHeight = 40.0 + MediaQuery.textScalerOf(context).scale(14);
    return GlassAppBar(
      centerTitle: false,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      title: ListSearchBar(
        glass: true,
        placeholder: '搜索任务',
        onQueryChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
        secondaryLabel: _isSelectMode ? '全不选' : null,
        allSelected: hasTasks && tasks.every(_selectedTasks.contains),
        onSelectAll: hasTasks ? _selectAll : null,
        onSecondary: _selectedTasks.isEmpty
            ? null
            : () {
                HapticFeedback.selectionClick();
                setState(_selectedTasks.clear);
              },
      ),
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(filterHeight),
        child: SizedBox(
          height: filterHeight,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _buildOperationBar()),
        ),
      ),
      actions: [
        _isSelectMode
            ? SelectionModeButton(selecting: true, onPressed: _exitSelectMode)
            : GlassButtonGroup.icons(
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
    child: IgnorePointer(
      ignoring: _isSelectMode,
      child: GlassSegmentedControl.scrollable(
        height: 36,
        labelPadding: const EdgeInsets.symmetric(horizontal: 12),
        segments: [for (final filter in DownloadFilterEnum.values) GlassSegment(label: filter.text)],
        selectedIndex: _selectedFilterEnum.index,
        onSegmentSelected: (index) {
          if (_isSelectMode) return;
          setState(() => _selectedFilterEnum = DownloadFilterEnum.values[index]);
        },
      ),
    ),
  );

  GlassButtonGroupItem _operationItem(IconData icon, String title, VoidCallback onTap, {Color? color}) {
    return GlassButtonGroupItem(
      label: title,
      onTap: () {
        HapticFeedback.mediumImpact();
        onTap();
      },
      icon: Builder(
        builder: (context) {
          final foreground = color ?? IconTheme.of(context).color ?? AppColors(context).label;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: foreground),
              const SizedBox(height: 3),
              Text(
                title,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: foreground),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 任务列表项
  Widget _buildTaskItem(BuildContext context, DownloadTask task) {
    final AppColors colors = AppColors(context);
    final String iconKind = task.isDirectory ? 'folder' : FileIcon.kindForExtension(task.extension);
    final bool selected = _isSelectMode && _selectedTasks.contains(task);
    const double iconGap = 8;
    final bool showTrailing = _isSelectMode || task.taskStatus != TaskStatus.completed;
    final selectionColor = selected ? colors.action.withValues(alpha: 0.14) : CupertinoColors.transparent;
    final overlayColor = _pressedTask == task
        ? Color.alphaBlend(colors.pressedOverlay, selectionColor)
        : selectionColor;
    return Container(
      foregroundDecoration: BoxDecoration(color: overlayColor),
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
              padding: EdgeInsetsDirectional.fromSTEB(
                16,
                8,
                16 + (showTrailing ? _taskTrailingIconSize + iconGap : 0),
                8,
              ),
              leading: Center(
                child: FaIcon(FileIcon.fontAwesome(iconKind), size: 36, color: colors.fileIconColor(iconKind)),
              ),
              leadingSize: 36,
              leadingToTitle: iconGap,
              title: MiddleEllipsisText(task.name, style: colors.itemNameStyle, maxLines: 1),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    SizedBox(
                      height: 4,
                      child: task.isCompleted
                          ? null
                          : GlassProgressIndicator.linear(
                              minWidth: 0,
                              backgroundColor: colors.mutedSurface,
                              color: task.taskStatus == TaskStatus.downloading ? colors.action : colors.secondary,
                              value: task.progress.isFinite ? task.progress.clamp(0.0, 1.0) : 0,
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
          if (showTrailing)
            PositionedDirectional(
              end: 16,
              top: 0,
              bottom: 0,
              width: _taskTrailingSize,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {}, // 行尾空白也不参与详情导航。
                child: Center(child: _buildTaskTrailing(context, task)),
              ),
            ),
        ],
      ),
    );
  }

  /// 任务列表项-尾部操作
  Widget _buildTaskTrailing(BuildContext context, DownloadTask task) {
    if (_isSelectMode) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _enterSelectMode(task),
        child: SizedBox(
          width: _taskTrailingSize,
          height: _taskTrailingSize,
          child: Center(
            child: Semantics(
              label: '选择 ${task.name}',
              child: Transform.translate(
                offset: AlignmentDirectional.centerEnd
                    .resolve(Directionality.of(context))
                    .alongOffset(const Offset((_taskTrailingSize - _taskTrailingIconSize) / 2, 0)),
                transformHitTests: false,
                child: ListSelectionCheckbox(
                  activeColor: AppColors(context).action,
                  value: _selectedTasks.contains(task),
                  onChanged: (_) => _enterSelectMode(task),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final (icon, actionable, label) = switch (task.taskStatus) {
      TaskStatus.downloading => (CupertinoIcons.pause_circle, true, '暂停下载'),
      TaskStatus.paused => (CupertinoIcons.play_circle, true, '继续下载'),
      TaskStatus.completed => (CupertinoIcons.check_mark_circled, false, '已完成'),
      TaskStatus.fail => (CupertinoIcons.arrow_clockwise_circle, true, '重试下载'),
      TaskStatus.error || TaskStatus.invalidated => (CupertinoIcons.exclamationmark_circle, false, '查看任务状态'),
      _ => (CupertinoIcons.clock, false, task.taskStatus.description),
    };
    final failed = task.taskStatus == TaskStatus.error || task.taskStatus == TaskStatus.invalidated;
    final isLocal = task.key?.keyType == kKeyTypeLocal;
    final color = actionable && !isLocal
        ? AppColors(context).action
        : failed
        ? AppColors(context).error
        : task.taskStatus == TaskStatus.completed
        ? AppColors(context).success
        : AppColors(context).secondary;
    final loading =
        _pendingActions.contains(task) ||
        task.taskStatus == TaskStatus.resolving ||
        task.taskStatus == TaskStatus.deleting;
    final child = loading
        ? const CupertinoActivityIndicator(radius: 10)
        : Icon(icon, size: _taskTrailingIconSize, color: color);
    // Cupertino 图字的圆形约占字框的 86%，放大后与复选框的可见直径一致。
    final controlIcon =
        actionable && !loading && (task.taskStatus == TaskStatus.downloading || task.taskStatus == TaskStatus.paused)
        ? Transform.scale(scale: 29 / _taskTrailingIconSize, transformHitTests: false, child: child)
        : child;
    if ((actionable && !isLocal) || failed) {
      return Semantics(
        label: '$label，${task.name}',
        child: CupertinoButton(
          minimumSize: const Size(44, 44),
          padding: EdgeInsets.zero,
          alignment: AlignmentDirectional.centerEnd,
          onPressed: loading
              ? null
              : () {
                  HapticFeedback.mediumImpact();
                  if (failed) {
                    showCupertinoDialog<void>(
                      context: context,
                      builder: (context) => CupertinoAlertDialog(
                        title: Text(task.taskStatus.description),
                        content: Text(
                          task.taskStatus == TaskStatus.invalidated ? '文件已失效，请检查保存位置。' : '任务下载失败，请检查链接、网络或日志。',
                        ),
                        actions: [
                          CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('好')),
                        ],
                      ),
                    );
                  } else {
                    if (task.isDownloading) {
                      _pauseTasks({task});
                    } else {
                      _resumeTasks({task});
                    }
                  }
                },
          child: controlIcon,
        ),
      );
    }
    return Semantics(
      label: '${task.name}，${task.taskStatus.description}',
      child: SizedBox(
        height: 44,
        child: Align(alignment: AlignmentDirectional.centerEnd, child: controlIcon),
      ),
    );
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
