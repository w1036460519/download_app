import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/settings_manager.dart';
import 'package:download_app/utils/file_icon.dart';
import 'package:download_app/utils/format_util.dart';
import 'package:flutter/services.dart';

import 'download_task.dart';
import 'download_detail_page.dart';
import 'log_manager.dart';
import 'task_status.dart';
import 'task_manager.dart';
import 'engine/download_task_handler.dart';

class DownloadCompactPage extends StatefulWidget {
  const DownloadCompactPage({super.key, this.onSelectModeChanged});

  final ValueChanged<bool>? onSelectModeChanged;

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
  DownloadFilterEnum _selectedFilterEnum = DownloadFilterEnum.all;

  bool _isSelectMode = false;
  final Set<DownloadTask> _pendingActions = {};

  /// 临时假数据：仿 Finder 下载目录视图构造的任务列表（后续接入真实引擎）
  ///
  /// 条目字段：(名称, 是否目录, 字节数)；目录 size 为 -1（未知）。
  static const List<(String, bool, int)> _mockEntries = [
    ('Snipaste_2026-10-27_10-40-17.png', false, 115 * 1024),
    ('file_type_icons_svg', true, -1),
    ('file_type_icons_svg.zip', false, 9 * 1024),
    ('WorkBuddy-darwin-arm64-334564-db0e9b51.dmg', false, 384 * 1024 * 1024),
    ('yuanbao_10065_universal.dmg', false, 102 * 1024 * 1024),
    ('file_type_icons_from_original_png', true, -1),
    ('file_type_icons_from_original_png.zip', false, 2307 * 1024),
    ('彩色文件类型图标库.png', false, 1363 * 1024),
    ('flutter_file_type_icons_v2', true, -1),
    ('flutter_file_type_icons_v2.zip', false, 8 * 1024),
    ('flutter_file_type_icons_refined', true, -1),
    ('flutter_file_type_icons', true, -1),
    ('跨平台下载器选择与删除界面展示.png', false, 1573 * 1024),
    ('下载器多平台 UI 展示板.png', false, 1573 * 1024),
    ('PBJDQL9.30(3)', true, -1),
    ('torrent', true, -1),
    ('PBJDQL9.30(2)', true, -1),
    ('安徽弘源化工科技股份_22_1792650995184.xlsx', false, 18 * 1024),
    ('ChatGPTInstaller.dmg', false, 869 * 1024),
    ('20261020 动态风险初始化配置.png', false, 1024 * 1024),
    ('应用_1792473155516.zip', false, 5 * 1024),
    ('empaer', true, -1),
    ('普通车辆入园预约.png', false, 769 * 1024),
    ('定位设备管理_普通车辆_ (1).png', false, 844 * 1024),
    ('动态风险指标配置-数据导出 (2).xlsx', false, 10 * 1024),
    ('定位设备管理_普通车辆_.png', false, 844 * 1024),
  ];

  List<DownloadTask> _buildMockTasks(String dirPath) {
    final now = DateTime.now();
    return [
      for (final (i, entry) in _mockEntries.indexed)
        () {
          final (name, isDir, size) = entry;
          // 目录：本地条目态，总量未知；文件：已完成 / 下载中 / 暂停三态轮换
          final totalSize = isDir ? -1 : size;
          final totalDone = switch ((isDir, i % 4)) {
            (true, _) => 0,
            (false, 0) => size,
            (false, 1) => size * 2 ~/ 3,
            (false, 2) => size ~/ 2,
            _ => size ~/ 3,
          };
          final completed = !isDir && totalDone == size;
          final paused = !isDir && !completed && i % 4 == 2;
          return DownloadTask(
            rootName: name,
            savePath: dirPath,
            fullPath: '$dirPath/$name',
            createTime: now.subtract(Duration(minutes: i * 7)),
            taskStatus: completed
                ? TaskStatus.completed
                : paused
                ? TaskStatus.paused
                : TaskStatus.downloading,
            totalSize: totalSize,
            totalDone: totalDone,
            progress: totalSize > 0 ? totalDone / totalSize : -1.0,
          );
        }(),
    ];
  }

  List<DownloadTask> _tasks = [];

  final Set<DownloadTask> _selectedTasks = {};

  @override
  void initState() {
    super.initState();
    _loadMockTasksAsync();
    TaskManager.instance.addListener(_onTasksChanged);
  }

  void _onTasksChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    TaskManager.instance.removeListener(_onTasksChanged);
    super.dispose();
  }

  /// 填充假数据（下载路径仅用于拼接 fullPath，为空时用占位目录）
  void _loadMockTasksAsync() {
    // 复用 SettingsManager 的下载路径解析链（用户配置 → 系统下载目录 → 回退）
    final dirPath = SettingsManager.instance.effectiveDownloadPath;
    LogManager.instance.i('下载路径 dirPath=$dirPath');
    setState(() => _tasks = _buildMockTasks(dirPath.isEmpty ? '/Downloads' : dirPath));
  }

  List<DownloadTask> get _getTasks {
    final tasks = [...TaskManager.instance.tasks, ..._tasks];
    switch (_selectedFilterEnum) {
      case DownloadFilterEnum.all:
        return tasks;
      case DownloadFilterEnum.downloading:
        return tasks.where((task) => task.taskStatus == TaskStatus.downloading).toList();
      case DownloadFilterEnum.completed:
        return tasks.where((task) => task.taskStatus == TaskStatus.completed).toList();
    }
  }

  /// 进入选择模式
  void _enterSelectMode(DownloadTask? task) {
    setState(() {
      _isSelectMode = true;
      if (task == null) return;
      if (_selectedTasks.contains(task)) {
        _selectedTasks.remove(task);
      } else {
        _selectedTasks.add(task);
      }
      if (_selectedTasks.isEmpty) {
        _isSelectMode = false;
      }
    });
    widget.onSelectModeChanged?.call(_isSelectMode);
  }

  /// 退出选择模式
  void _exitSelectMode() {
    setState(() {
      _isSelectMode = false;
      _selectedTasks.clear();
    });
    widget.onSelectModeChanged?.call(_isSelectMode);
  }

  /// 全选
  void _selectAll() {
    setState(() {
      _selectedTasks.addAll(_getTasks);
    });
  }

  /// 反选
  void _selectInvert() {
    setState(() {
      _selectedTasks.removeAll(_getTasks.where((task) => _selectedTasks.contains(task)));
    });
  }

  /// 全部暂停
  Future<void> _pauseAll() => _pauseTasks(_getTasks.toSet());

  /// 全部开始
  Future<void> _startAll() => _resumeTasks(_getTasks.toSet());

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: _buildNavigationBar(context),
      backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Stack(
            children: [
              Column(
                children: [
                  _buildOperationBar(context),
                  Expanded(child: _buildBody(context)),
                ],
              ),
              if (_isSelectMode) _buildBottomOperationBar(context),
            ],
          ),
        ),
      ),
    );
  }

  // 导航栏
  ObstructingPreferredSizeWidget _buildNavigationBar(BuildContext context) {
    return CupertinoNavigationBar(
      backgroundColor: CupertinoColors.secondarySystemBackground.resolveFrom(context),
      automaticBackgroundVisibility: false,
      leading: _isSelectMode
          ? CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              foregroundColor: CupertinoColors.label.resolveFrom(context),
              onPressed: _exitSelectMode,
              child: const Text('取消'),
            )
          : null,
      middle: !_isSelectMode
          ? Text('下载')
          : (_selectedTasks.isEmpty ? Text('选择') : Text('已选 ${_selectedTasks.length} 项')),
      trailing: !_isSelectMode
          ? CupertinoMenuAnchor(
              constraints: const BoxConstraints(maxWidth: 120),
              menuChildren: [
                CupertinoMenuItem(
                  leading: const Icon(CupertinoIcons.check_mark_circled, size: 20),
                  onPressed: () => _enterSelectMode(null),
                  child: const Text('选择任务'),
                ),
                CupertinoMenuItem(
                  leading: Icon(CupertinoIcons.pause, size: 20),
                  onPressed: () => _pauseAll(),
                  child: Text('全部暂停'),
                ),
                CupertinoMenuItem(
                  leading: Icon(CupertinoIcons.play, size: 20),
                  onPressed: () => _startAll(),
                  child: Text('全部开始'),
                ),
              ],
              builder: (BuildContext context, MenuController controller, Widget? child) {
                return CupertinoButton(
                  minimumSize: const Size(44, 44),
                  padding: EdgeInsets.zero,
                  color: CupertinoColors.transparent,
                  onPressed: () {
                    if (controller.isOpen) {
                      controller.close();
                    } else {
                      controller.open();
                    }
                  },
                  child: Icon(
                    CupertinoIcons.line_horizontal_3_decrease_circle,
                    semanticLabel: '下载操作',
                    color: CupertinoColors.label.resolveFrom(context),
                    size: 30,
                  ),
                );
              },
            )
          : CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: () => _selectedTasks.length == _getTasks.length ? _selectInvert() : _selectAll(),
              child: Text(_selectedTasks.length == _getTasks.length ? '取消全选' : '全选'),
            ),
    );
  }

  /// 操作栏 - 过滤器
  Widget _buildOperationBar(BuildContext context) {
    final theme = CupertinoTheme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Wrap(
          spacing: 10,
          runSpacing: 4,
          children: [
            for (final filter in DownloadFilterEnum.values)
              Semantics(
                selected: _selectedFilterEnum == filter,
                child: CupertinoButton(
                  minimumSize: const Size(44, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  borderRadius: BorderRadius.circular(8),
                  onPressed: () => setState(() => _selectedFilterEnum = filter),
                  color: _selectedFilterEnum == filter
                      ? theme.primaryColor
                      : CupertinoColors.tertiarySystemFill.resolveFrom(context),
                  foregroundColor: _selectedFilterEnum == filter
                      ? CupertinoColors.white
                      : CupertinoColors.secondaryLabel.resolveFrom(context),
                  child: Text(
                    filter.text,
                    style: theme.textTheme.textStyle.copyWith(
                      fontSize: 15,
                      color: _selectedFilterEnum == filter
                          ? CupertinoColors.white
                          : CupertinoColors.secondaryLabel.resolveFrom(context),
                      fontWeight: _selectedFilterEnum == filter ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildOperationButton({
    required IconData icon,
    required String title,
    required VoidCallback? onPressed,
    Color? color,
  }) {
    final foregroundColor = color ?? CupertinoColors.label.resolveFrom(context);

    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      minimumSize: const Size(44, 44),
      onPressed: onPressed,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 25, color: foregroundColor),
          const SizedBox(height: 3),
          Text(
            title,
            style: CupertinoTheme.of(context).textTheme.textStyle.copyWith(fontSize: 13, color: foregroundColor),
          ),
        ],
      ),
    );
  }

  /// 底部操作栏 选择模式时展示（暂停、继续、删除）
  Widget _buildBottomOperationBar(BuildContext context) {
    return AnimatedPositioned(
      left: 0,
      right: 0,
      bottom: 12,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: _isSelectMode ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 350),
        child: IgnorePointer(
          ignoring: !_isSelectMode,
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 320, minHeight: 64),
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: CupertinoColors.secondarySystemBackground.resolveFrom(context),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: CupertinoColors.separator.resolveFrom(context), width: 0.5),
                boxShadow: [
                  BoxShadow(
                    color: CupertinoColors.black.withValues(alpha: 0.10),
                    blurRadius: 20,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildOperationButton(
                    icon: CupertinoIcons.pause_circle,
                    title: '暂停',
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      _pauseTasks(_selectedTasks.toSet());
                    },
                  ),
                  _buildOperationButton(
                    icon: CupertinoIcons.play_circle,
                    title: '继续',
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      _resumeTasks(_selectedTasks.toSet());
                    },
                  ),
                  _buildOperationButton(
                    icon: CupertinoIcons.trash,
                    title: '删除',
                    color: CupertinoColors.systemRed.resolveFrom(context),
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 任务列表页
  Widget _buildBody(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(13) / 13;
    final listToBottom = _isSelectMode ? 100.0 + 32 * textScale : 16.0;
    return ListView.separated(
      padding: EdgeInsets.only(bottom: listToBottom),
      itemCount: _getTasks.length,
      separatorBuilder: (context, index) => const SizedBox(height: 20),
      itemBuilder: (context, index) {
        return _buildTaskItem(context, _getTasks[index]);
      },
    );
  }

  /// 任务列表项
  Widget _buildTaskItem(BuildContext context, DownloadTask task) {
    final textStyle = CupertinoTheme.of(context).textTheme.textStyle;
    final largeText = MediaQuery.textScalerOf(context).scale(17) > 23;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (_isSelectMode) {
                  _enterSelectMode(task);
                } else {
                  Navigator.of(context).push(
                    CupertinoPageRoute(
                      builder: (_) => DownloadDetailPage(
                        task: task,
                        onDeleted: () {
                          if (task.key == null && mounted) {
                            setState(() {
                              _tasks.remove(task);
                              _selectedTasks.remove(task);
                            });
                          }
                        },
                      ),
                    ),
                  );
                }
              },
              onLongPress: () {
                if (_isSelectMode) return;
                HapticFeedback.mediumImpact();
                _enterSelectMode(task);
              },
              child: CupertinoListTile(
                padding: const EdgeInsets.symmetric(vertical: 4),
                leading: FileIcon.of(task.fullPath, size: 45),
                leadingSize: 45,
                leadingToTitle: 15,
                backgroundColorActivated: CupertinoColors.tertiarySystemFill.resolveFrom(context),
                title: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 5,
                  children: [
                    Text(
                      task.name,
                      style: textStyle.copyWith(fontSize: 17),
                      maxLines: largeText ? 4 : 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (!task.isCompleted)
                      CupertinoLinearActivityIndicator(
                        height: 2.5,
                        color: CupertinoTheme.of(context).primaryColor,
                        progress: task.progress < 0 ? 0.0 : task.progress,
                      ),
                  ],
                ),
                subtitle: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        task.isCompleted
                            ? FormatUtil.size(task.totalSize)
                            : '${FormatUtil.size(task.totalSize)}｜${task.taskStatus.description}',
                        style: textStyle.copyWith(
                          fontSize: 13,
                          color: CupertinoColors.secondaryLabel.resolveFrom(context),
                        ),
                        maxLines: largeText ? 3 : 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (!task.isCompleted)
                      Text(
                        task.progressPercent,
                        style: textStyle.copyWith(
                          fontSize: 13,
                          color: CupertinoColors.secondaryLabel.resolveFrom(context),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {}, // 行尾空白也不参与详情导航。
            child: SizedBox(width: 44, child: Center(child: _buildTaskTrailing(context, task))),
          ),
        ],
      ),
    );
  }

  Future<void> _pauseTasks(Set<DownloadTask> tasks) async {
    try {
      await _operateTasks(tasks, pause: true);
    } finally {
      if (mounted) _exitSelectMode();
    }
  }

  Future<void> _resumeTasks(Set<DownloadTask> tasks) async {
    try {
      await _operateTasks(tasks, pause: false);
    } finally {
      if (mounted) _exitSelectMode();
    }
  }

  Future<void> _operateTasks(Set<DownloadTask> tasks, {required bool pause}) async {
    final errors = <String>[];
    // 固定快照，避免回调或选择状态变化影响当前批次。
    for (final task in tasks.toList()) {
      if (!mounted) break;
      if (_pendingActions.contains(task) || task.key?.keyType == kKeyTypeLocal) continue;
      final eligible = pause
          ? {TaskStatus.downloading, TaskStatus.queued, TaskStatus.resolving}.contains(task.taskStatus)
          : {TaskStatus.paused, TaskStatus.fail}.contains(task.taskStatus);
      if (!eligible) continue;
      setState(() => _pendingActions.add(task));
      try {
        if (task.key == null) {
          task.taskStatus = pause ? TaskStatus.paused : TaskStatus.downloading;
        } else {
          final error = pause
              ? await DownloadTaskHandler.instance.pauseTask(task)
              : await DownloadTaskHandler.instance.resumeTask(task);
          if (error != null) errors.add('${task.name}：$error');
        }
      } catch (error) {
        errors.add('${task.name}：$error');
      } finally {
        if (mounted) setState(() => _pendingActions.remove(task));
      }
    }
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

  /// 任务列表项-尾部操作
  Widget _buildTaskTrailing(BuildContext context, DownloadTask task) {
    if (_isSelectMode) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _enterSelectMode(task),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Transform.scale(
              scale: 1.3,
              child: Semantics(
                label: '选择 ${task.name}',
                child: CupertinoCheckbox(
                  shape: const CircleBorder(),
                  value: _selectedTasks.contains(task),
                  onChanged: (checked) => {
                    setState(() {
                      if (checked == true) {
                        _selectedTasks.add(task);
                      } else {
                        _selectedTasks.remove(task);
                      }
                    }),
                  },
                ),
              ),
            ),
          ),
        ),
      );
    }

    final (icon, actionable, label) = switch (task.taskStatus) {
      TaskStatus.downloading => (CupertinoIcons.pause_circle, true, '暂停下载'),
      TaskStatus.paused => (CupertinoIcons.arrow_down_circle, true, '继续下载'),
      TaskStatus.completed => (CupertinoIcons.check_mark_circled, false, '已完成'),
      TaskStatus.fail => (CupertinoIcons.arrow_clockwise_circle, true, '重试下载'),
      TaskStatus.error || TaskStatus.invalidated => (CupertinoIcons.exclamationmark_circle, false, '查看任务状态'),
      _ => (CupertinoIcons.clock, false, task.taskStatus.description),
    };
    final failed = task.taskStatus == TaskStatus.error || task.taskStatus == TaskStatus.invalidated;
    final isLocal = task.key?.keyType == kKeyTypeLocal;
    final color = actionable && !isLocal
        ? CupertinoTheme.of(context).primaryColor
        : failed
        ? CupertinoColors.systemRed.resolveFrom(context)
        : task.taskStatus == TaskStatus.completed
        ? CupertinoColors.systemGreen.resolveFrom(context)
        : CupertinoColors.secondaryLabel.resolveFrom(context);
    final loading =
        _pendingActions.contains(task) ||
        task.taskStatus == TaskStatus.resolving ||
        task.taskStatus == TaskStatus.deleting;
    final child = loading ? const CupertinoActivityIndicator(radius: 10) : Icon(icon, size: 25, color: color);
    if ((actionable && !isLocal) || failed) {
      return Semantics(
        label: '$label，${task.name}',
        child: CupertinoButton(
          minimumSize: const Size(44, 44),
          padding: EdgeInsets.zero,
          onPressed: loading
              ? null
              : () {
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
          child: child,
        ),
      );
    }
    return Semantics(
      label: '${task.name}，${task.taskStatus.description}',
      child: SizedBox(width: 44, height: 44, child: Center(child: child)),
    );
  }
}
