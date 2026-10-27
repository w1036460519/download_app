import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/settings_manager.dart';
import 'package:download_app/utils/file_icon.dart';
import 'package:download_app/utils/format_util.dart';
import 'package:flutter/services.dart';

import 'download_task.dart';
import 'log_manager.dart';
import 'task_status.dart';

class DownloadCompactPage extends StatefulWidget {
  const DownloadCompactPage({super.key});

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
  }

  /// 填充假数据（下载路径仅用于拼接 fullPath，为空时用占位目录）
  void _loadMockTasksAsync() {
    // 复用 SettingsManager 的下载路径解析链（用户配置 → 系统下载目录 → 回退）
    final dirPath = SettingsManager.instance.effectiveDownloadPath;
    LogManager.instance.i('下载路径 dirPath=$dirPath');
    setState(() => _tasks = _buildMockTasks(dirPath.isEmpty ? '/Downloads' : dirPath));
  }

  List<DownloadTask> get _getTasks {
    switch (_selectedFilterEnum) {
      case DownloadFilterEnum.all:
        return _tasks;
      case DownloadFilterEnum.downloading:
        return _tasks.where((task) => task.taskStatus == TaskStatus.downloading).toList();
      case DownloadFilterEnum.completed:
        return _tasks.where((task) => task.taskStatus == TaskStatus.completed).toList();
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
  }

  /// 退出选择模式
  void _exitSelectMode() {
    setState(() {
      _isSelectMode = false;
      _selectedTasks.clear();
    });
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

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: _buildNavigationBar(context),
      backgroundColor: CupertinoColors.tertiarySystemBackground.resolveFrom(context),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            children: [
              _buildOperationBar(context),
              Expanded(child: _buildBody(context)),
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
      leading: _isSelectMode ? GestureDetector(onTap: _exitSelectMode, child: Text('取消')) : null,
      middle: !_isSelectMode
          ? Text('下载')
          : (_selectedTasks.isEmpty ? Text('选择') : Text('已选 ${_selectedTasks.length} 项')),
      trailing: !_isSelectMode
          ? CupertinoMenuAnchor(
              constraints: const BoxConstraints(maxWidth: 120),
              menuChildren: [
                CupertinoMenuItem(
                  leading: Icon(CupertinoIcons.pause, size: 20),
                  onPressed: () {
                    debugPrint('全部暂停');
                  },
                  child: Text('全部暂停'),
                ),
                CupertinoMenuItem(
                  leading: Icon(CupertinoIcons.play, size: 20),
                  onPressed: () {
                    debugPrint('全部开始');
                  },
                  child: Text('全部开始'),
                ),
              ],
              builder: (BuildContext context, MenuController controller, Widget? child) {
                return CupertinoButton(
                  sizeStyle: CupertinoButtonSize.small,
                  color: CupertinoColors.transparent,
                  onPressed: () {
                    controller.open();
                  },
                  child: Icon(
                    CupertinoIcons.line_horizontal_3_decrease_circle,
                    color: CupertinoColors.label.resolveFrom(context),
                    size: 30,
                  ),
                );
              },
            )
          : GestureDetector(
              onTap: () => _selectedTasks.length == _getTasks.length ? _selectInvert() : _selectAll(),
              child: (_selectedTasks.length == _getTasks.length
                  ? Text('取消全选', style: TextStyle(color: CupertinoColors.systemBlue.resolveFrom(context)))
                  : Text('全选', style: TextStyle(color: CupertinoColors.systemBlue.resolveFrom(context)))),
            ),
    );
  }

  // 操作栏
  Widget _buildOperationBar(BuildContext context) {
    CupertinoThemeData themeData = CupertinoTheme.of(context);
    Color foregroundColor = CupertinoColors.label.resolveFrom(context);
    Color backgroundColor = CupertinoColors.secondarySystemBackground.resolveFrom(context);
    Color foregroundSelectedColor = themeData.primaryContrastingColor;
    Color backgroundSelectedColor = themeData.primaryColor;
    TextStyle textStyleBtn = TextStyle(fontWeight: FontWeight.w500);

    return SizedBox(
      child: Padding(
        padding: EdgeInsets.only(bottom: 10),
        child: Column(
          children: [
            Row(
              children: [
                for (final (i, filter) in DownloadFilterEnum.values.indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  CupertinoButton(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    sizeStyle: CupertinoButtonSize.small,
                    borderRadius: BorderRadius.circular(8),
                    onPressed: () => setState(() => _selectedFilterEnum = filter),
                    color: _selectedFilterEnum == filter ? backgroundSelectedColor : backgroundColor,
                    foregroundColor: _selectedFilterEnum == filter ? foregroundSelectedColor : foregroundColor,
                    child: Text(filter.text, style: textStyleBtn),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  // 任务列表
  Widget _buildBody(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 10),
      itemCount: _getTasks.length,
      separatorBuilder: (context, index) => const SizedBox(height: 20),
      itemBuilder: (context, index) {
        return _buildTaskItem(context, _getTasks[index]);
      },
    );
  }

  Widget _buildTaskItem(BuildContext context, DownloadTask task) {
    final textStyle = CupertinoTheme.of(context).textTheme.textStyle;

    return GestureDetector(
      onTap: () {
        if (_isSelectMode) _enterSelectMode(task);
      },
      onLongPress: () {
        HapticFeedback.mediumImpact();
        _enterSelectMode(task);
      },
      child: CupertinoListTile(
        padding: const EdgeInsets.symmetric(vertical: 0),
        leading: FileIcon.of(task.fullPath, size: 40),
        leadingSize: 40,
        leadingToTitle: 15,
        backgroundColorActivated: CupertinoColors.systemGrey.resolveFrom(context),
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 5,
          children: [
            Text(task.name, style: textStyle.copyWith(fontSize: 15), maxLines: 2, overflow: TextOverflow.ellipsis),
            if (!task.isCompleted)
              CupertinoLinearActivityIndicator(
                height: 2.5,
                color: CupertinoColors.activeBlue.resolveFrom(context),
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
                style: textStyle.copyWith(fontSize: 12, color: CupertinoColors.secondaryLabel.resolveFrom(context)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (!task.isCompleted)
              Text(
                task.progressPercent,
                style: textStyle.copyWith(fontSize: 12, color: CupertinoColors.secondaryLabel.resolveFrom(context)),
              ),
          ],
        ),
        trailing: Padding(padding: const EdgeInsets.only(left: 12), child: _buildTaskTrailing(context, task)),
      ),
    );
  }

  /// 任务行尾部操作
  Widget _buildTaskTrailing(BuildContext context, DownloadTask task) {
    if (_isSelectMode) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _enterSelectMode(task),
        child: SizedBox(
          width: 32,
          child: Center(
            child: Transform.scale(
              scale: 1.3,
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
      );
    }

    return SizedBox(
      width: 32,
      child: switch (task.taskStatus) {
        TaskStatus.paused => Icon(
          CupertinoIcons.cloud_download,
          size: 20,
          color: CupertinoColors.label.resolveFrom(context),
        ),
        TaskStatus.downloading => Icon(
          CupertinoIcons.pause_circle,
          size: 20,
          color: CupertinoColors.label.resolveFrom(context),
        ),
        _ => null,
      },
    );
  }
}
