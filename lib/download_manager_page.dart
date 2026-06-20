import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'download_manager.dart';
import 'download_task.dart';
import 'engine/magnet/magnet_task_handler.dart';
import 'log_manager.dart';
import 'settings_page.dart';
import 'task_manager.dart';
import 'task_status.dart';
import 'components/animations.dart';
import 'utils/responsive_layout.dart';

/// 筛选类型
enum _FilterType { all, downloading, paused, completed }

/// 右侧面板视图类型
enum _ViewType { tasks, settings }

/// 下载管理器主页
///
/// 响应式布局：
/// - 宽屏（>= 768）：侧栏 + 主内容
/// - 窄屏（< 768）：底部 TabBar + 主内容
class DownloadManagerPage extends StatefulWidget {
  const DownloadManagerPage({super.key});

  @override
  State<DownloadManagerPage> createState() => _DownloadManagerPageState();
}

class _DownloadManagerPageState extends State<DownloadManagerPage> {
  final DownloadManager _downloadManager = DownloadManager.instance;
  final TaskManager _taskManager = TaskManager.instance;

  String? _downloadPath;
  final TextEditingController _magnetController = TextEditingController();
  final LogManager _logManager = LogManager.instance;

  // 批量删除模式
  bool _isBatchMode = false;
  final Set<int> _selectedTaskIds = {};
  bool _deleteLocalFiles = false;

  // 筛选
  _FilterType _filterType = _FilterType.all;

  // 右侧面板视图
  _ViewType _currentView = _ViewType.tasks;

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
    if (mounted) setState(() {});
  }

  void _log(String message) {
    _logManager.i(message);
  }

  // ========== 下载统计 ==========

  int get _totalDownloadRate {
    return _taskManager.tasks
        .where((t) => t.isDownloading)
        .fold(0, (sum, t) => sum + (t.downloadRate > 0 ? t.downloadRate : 0));
  }

  int get _totalDownloaded {
    return _taskManager.tasks.fold(
      0,
      (sum, t) => sum + (t.totalDone > 0 ? t.totalDone : 0),
    );
  }

  String get _remainingTime {
    final rate = _totalDownloadRate;
    if (rate <= 0) return '--';
    final totalRemaining = _taskManager.tasks.fold(0, (sum, t) {
      if (t.totalSize < 0 || t.totalDone < 0) return sum;
      return sum + (t.totalSize - t.totalDone).clamp(0, t.totalSize);
    });
    if (totalRemaining <= 0) return '--';
    final seconds = totalRemaining ~/ rate;
    if (seconds < 60) return '${seconds}秒';
    final minutes = seconds ~/ 60;
    if (minutes < 60) return '约${minutes}分钟';
    final hours = minutes ~/ 60;
    return '约${hours}小时';
  }

  int _countByStatus(_FilterType type) {
    switch (type) {
      case _FilterType.all:
        return _taskManager.tasks.length;
      case _FilterType.downloading:
        return _taskManager.tasks.where((t) => t.isDownloading).length;
      case _FilterType.paused:
        return _taskManager.tasks.where((t) => t.isPaused).length;
      case _FilterType.completed:
        return _taskManager.tasks
            .where((t) => t.isCompleted || t.taskStatus == TaskStatus.completed)
            .length;
    }
  }

  // ========== 过滤任务列表 ==========

  List<DownloadTask> get _filteredTasks {
    final tasks = _taskManager.tasks;
    switch (_filterType) {
      case _FilterType.downloading:
        return tasks.where((t) => t.isDownloading).toList();
      case _FilterType.paused:
        return tasks.where((t) => t.isPaused).toList();
      case _FilterType.completed:
        return tasks
            .where((t) => t.isCompleted || t.taskStatus == TaskStatus.completed)
            .toList();
      case _FilterType.all:
        return tasks;
    }
  }

  // ========== 格式化 ==========

  static String _formatSize(int bytes) {
    if (bytes < 0) return '--';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  static String _formatSpeed(int bytesPerSec) {
    if (bytesPerSec < 0) return '--';
    if (bytesPerSec < 1024) return '$bytesPerSec B/s';
    if (bytesPerSec < 1024 * 1024) {
      return '${(bytesPerSec / 1024).toStringAsFixed(1)} KB/s';
    }
    return '${(bytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s';
  }

  // ========== 初始化 ==========

  Future<String> _getDownloadPath() async {
    const suffixPath = "/leopard/downloads";
    Directory? directory;
    try {
      directory = await getDownloadsDirectory();
    } catch (e, stack) {
      _log("获取下载目录失败: $e, 堆栈: $stack");
    }
    directory ??= await getApplicationSupportDirectory();
    final basePath = '${directory.path}$suffixPath';
    final downloadDirectory = Directory(basePath);
    if (!await downloadDirectory.exists()) {
      await downloadDirectory.create(recursive: true);
    }
    return basePath;
  }

  Future<void> _initSession() async {
    try {
      _log('初始化下载管理器...');
      if (!Platform.isIOS) {
        _downloadManager.registerHandler(MagnetTaskHandler.instance);
      }
      await _downloadManager.loadTasks();
      await _downloadManager.initializeHandlers();
      _log('下载管理器初始化成功');
      _downloadPath = await _getDownloadPath();
      _log('下载路径: $_downloadPath');
    } catch (e, stack) {
      _log('初始化失败: $e');
      _log('堆栈: $stack');
    }
  }

  // ========== 任务操作 ==========

  void _showError(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('错误'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  Future<void> _addFromTorrentFile() async {
    if (_downloadPath == null) {
      _log('下载路径未初始化');
      return;
    }
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['torrent'],
        allowMultiple: true,
      );
      if (result == null || result.files.isEmpty) {
        _log('用户取消选择');
        return;
      }
      final filePaths = result.files
          .where((f) => f.path != null)
          .map((f) => f.path!)
          .toList();
      if (filePaths.isEmpty) {
        _log('未选择有效文件');
        return;
      }
      _log('选择 ${filePaths.length} 个文件');
      final taskIdentity = await _downloadManager.addFileTask(
        filePaths,
        _downloadPath!,
      );
      if (taskIdentity.isEmpty) {
        _log('添加失败');
        return;
      }
      _log('添加成功: ${taskIdentity.length}个任务');
    } catch (e, stack) {
      _log('添加失败: $e');
      _log('堆栈: $stack');
    }
  }

  Future<void> _addFromMagnet() async {
    if (_downloadPath == null) {
      _log('下载路径未初始化');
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
        _downloadPath!,
      );
      if (infoHashes.isEmpty) {
        _log('添加失败（可能该类型任务不支持）');
        return;
      }
      _log('添加成功: ${infoHashes.length}个任务');
      _magnetController.clear();
    } catch (e, stack) {
      _log('添加失败: $e');
      _log('堆栈: $stack');
    }
  }

  void _showAddTaskSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.file_open_outlined),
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
            ListTile(
              leading: const Icon(Icons.close),
              title: const Text('取消'),
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }

  void _showMagnetInputDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加 Magnet 链接'),
        content: TextField(
          controller: _magnetController,
          decoration: const InputDecoration(
            hintText: 'magnet:?xt=urn:btih:...',
          ),
          maxLines: 2,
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
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除任务'),
        content: Text('确定要删除 "${task.name}" 吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _removeTask(task, deleteFiles: false);
            },
            child: const Text('仅移除'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () {
              Navigator.pop(context);
              _removeTask(task, deleteFiles: true);
            },
            child: const Text('删除文件'),
          ),
        ],
      ),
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

  void _selectAllTasks() {
    final filteredTasks = _filteredTasks;
    setState(() {
      final allSelected =
          filteredTasks.isNotEmpty &&
          filteredTasks.every((t) => _selectedTaskIds.contains(t.id));
      if (allSelected) {
        _selectedTaskIds.removeWhere(
          (id) => filteredTasks.any((t) => t.id == id),
        );
      } else {
        for (final task in filteredTasks) {
          if (task.id != null) _selectedTaskIds.add(task.id!);
        }
      }
    });
  }

  Future<void> _batchPauseTasks() async {
    final tasksToPause = _taskManager.tasks
        .where((t) => _selectedTaskIds.contains(t.id))
        .where((t) => t.isDownloading)
        .toList();
    for (final task in tasksToPause) {
      await _downloadManager.pauseTask(task);
    }
    _log('已暂停 ${tasksToPause.length} 个任务');
  }

  Future<void> _batchResumeTasks() async {
    final tasksToResume = _taskManager.tasks
        .where((t) => _selectedTaskIds.contains(t.id))
        .where((t) {
          final isFinished =
              t.isCompleted || t.taskStatus == TaskStatus.completed;
          if (isFinished) return false;
          return !t.isDownloading;
        })
        .toList();
    for (final task in tasksToResume) {
      await _downloadManager.resumeTask(task);
    }
    _log('已恢复 ${tasksToResume.length} 个任务');
  }

  void _showBatchDeleteDialog() {
    _deleteLocalFiles = false;
    final selectedTasks = _taskManager.tasks
        .where((t) => _selectedTaskIds.contains(t.id))
        .toList();
    final displayNames = selectedTasks.take(10).map((t) => t.name).toList();
    if (selectedTasks.length > 10) displayNames.add('...');

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('确认删除 ${_selectedTaskIds.length} 项任务?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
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
                          ? Theme.of(context).colorScheme.outline
                          : null,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () {
                  setDialogState(() => _deleteLocalFiles = !_deleteLocalFiles);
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
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () {
                Navigator.pop(context);
                _executeBatchDelete();
              },
              child: Text('删除 (${_selectedTaskIds.length})'),
            ),
          ],
        ),
      ),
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
    return ResponsiveBuilder(
      builder: (context, screenType) {
        switch (screenType) {
          case ScreenType.mobile:
            return _buildMobileLayout(context);
          case ScreenType.tablet:
            return _buildTabletLayout(context);
          case ScreenType.desktop:
            return _buildDesktopLayout(context);
        }
      },
    );
  }

  /// 桌面端布局：宽侧边栏 + 主内容 + 可选详情面板
  Widget _buildDesktopLayout(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            SizedBox(width: 280, child: _buildSidebar(context)),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(
              flex: 2,
              child: _currentView == _ViewType.settings
                  ? const SettingsBody()
                  : _buildMainContent(context),
            ),
          ],
        ),
      ),
      floatingActionButton: _currentView == _ViewType.tasks
          ? SpringScale(
              onTap: _showAddTaskSheet,
              child: FloatingActionButton(
                onPressed: _showAddTaskSheet,
                child: const Icon(Icons.add),
              ),
            )
          : null,
    );
  }

  /// 平板端布局：窄侧边栏 + 主内容
  Widget _buildTabletLayout(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            SizedBox(width: 220, child: _buildSidebar(context)),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(
              child: _currentView == _ViewType.settings
                  ? const SettingsBody()
                  : _buildMainContent(context),
            ),
          ],
        ),
      ),
      floatingActionButton: _currentView == _ViewType.tasks
          ? SpringScale(
              onTap: _showAddTaskSheet,
              child: FloatingActionButton(
                onPressed: _showAddTaskSheet,
                child: const Icon(Icons.add),
              ),
            )
          : null,
    );
  }

  /// 移动端布局：底部 NavigationBar + 主内容
  Widget _buildMobileLayout(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _currentView == _ViewType.settings
                  ? const SettingsBody()
                  : _buildMainContent(context),
            ),
            if (_isBatchMode) _buildBatchDeleteBar(),
          ],
        ),
      ),
      bottomNavigationBar: _isBatchMode
          ? null
          : NavigationBar(
              selectedIndex: _FilterType.values.indexOf(_filterType),
              onDestinationSelected: (index) {
                setState(() {
                  _filterType = _FilterType.values[index];
                  _currentView = _ViewType.tasks;
                });
              },
              destinations: _FilterType.values.map((type) {
                return NavigationDestination(
                  icon: Icon(_filterIcon(type)),
                  label: _filterLabel(type),
                );
              }).toList(),
            ),
      floatingActionButton: _currentView == _ViewType.tasks && !_isBatchMode
          ? SpringScale(
              onTap: _showAddTaskSheet,
              child: FloatingActionButton(
                onPressed: _showAddTaskSheet,
                child: const Icon(Icons.add),
              ),
            )
          : null,
    );
  }

  /// 侧栏（宽屏）
  Widget _buildSidebar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 260,
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                  child: Text(
                    '任务筛选',
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.outline,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                ..._FilterType.values.map((type) {
                  final index = _FilterType.values.indexOf(type);
                  return FadeSlideIn(
                    delayMs: index * 50,
                    offset: 12,
                    child: _buildFilterTile(type),
                  );
                }),
                const Divider(height: 24),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                  child: Text(
                    '下载统计',
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.outline,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                _buildStatsCard(context),
              ],
            ),
          ),
          const Divider(height: 1),
          InkWell(
            onTap: () => setState(() => _currentView = _ViewType.settings),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: _currentView == _ViewType.settings
                  ? colorScheme.primaryContainer
                  : null,
              child: Row(
                children: [
                  Icon(
                    Icons.settings_outlined,
                    size: 20,
                    color: _currentView == _ViewType.settings
                        ? colorScheme.primary
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '设置',
                    style: TextStyle(
                      fontSize: 16,
                      color: _currentView == _ViewType.settings
                          ? colorScheme.primary
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 筛选项
  Widget _buildFilterTile(_FilterType type) {
    final isSelected = _filterType == type;
    final count = _countByStatus(type);
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() {
        _filterType = type;
        _currentView = _ViewType.tasks;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? colorScheme.secondaryContainer : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(
              _filterIcon(type),
              color: isSelected ? colorScheme.secondary : null,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(_filterLabel(type))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: isSelected
                    ? colorScheme.secondary
                    : colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  color: isSelected
                      ? colorScheme.onSecondary
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 统计卡片
  Widget _buildStatsCard(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            _buildStatRow('总速度', _formatSpeed(_totalDownloadRate), colorScheme),
            const SizedBox(height: 8),
            _buildStatRow('已下载', _formatSize(_totalDownloaded), colorScheme),
            const SizedBox(height: 8),
            _buildStatRow('剩余时间', _remainingTime, colorScheme),
          ],
        ),
      ),
    );
  }

  Widget _buildStatRow(String label, String value, ColorScheme colorScheme) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: colorScheme.outline)),
        Text(
          value,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  /// 主内容区
  Widget _buildMainContent(BuildContext context) {
    final tasks = _filteredTasks;
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Text(
                _filterLabel(_filterType),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '共 ${tasks.length} 个任务',
                style: TextStyle(fontSize: 13, color: colorScheme.outline),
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
                          color: colorScheme.outlineVariant,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '暂无下载任务',
                        style: TextStyle(
                          color: colorScheme.outline,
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
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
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

  /// 任务卡片
  Widget _buildTaskItem(DownloadTask task) {
    final rawProgress = task.progress > 1.0
        ? task.progress / 100.0
        : task.progress;
    final isFinished =
        task.isCompleted || task.taskStatus == TaskStatus.completed;
    final isDownloading = task.isDownloading;
    final isPaused = task.isPaused;
    final isSelected = _selectedTaskIds.contains(task.id);
    final colorScheme = Theme.of(context).colorScheme;

    return GestureDetector(
      onLongPress: !_isBatchMode && task.id != null
          ? () => _enterBatchMode(task.id!)
          : null,
      onTap: _isBatchMode && task.id != null
          ? () => _toggleTaskSelection(task.id!)
          : null,
      child: Card(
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
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: PulseAnimation(
                  isActive: isDownloading,
                  child: Icon(
                    isFinished
                        ? Icons.check
                        : isPaused
                        ? Icons.pause
                        : Icons.cloud_download_outlined,
                    color: isFinished
                        ? colorScheme.primary
                        : isPaused
                        ? colorScheme.tertiary
                        : colorScheme.primary,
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
                              color: colorScheme.outline,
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

  /// 批量删除栏
  Widget _buildBatchDeleteBar() {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final selectedTasks = _taskManager.tasks
        .where((t) => _selectedTaskIds.contains(t.id))
        .toList();
    final colorScheme = Theme.of(context).colorScheme;

    bool hasDownloading = false;
    bool hasPaused = false;
    for (final task in selectedTasks) {
      final isFinished =
          task.isCompleted || task.taskStatus == TaskStatus.completed;
      if (isFinished) continue;
      if (task.isDownloading) {
        hasDownloading = true;
      } else {
        hasPaused = true;
      }
    }

    return Container(
      width: double.infinity,
      height: 56 + bottomPadding,
      padding: EdgeInsets.only(bottom: bottomPadding),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: colorScheme.outlineVariant, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          SpringScale(
            onTap: _selectedTaskIds.isEmpty ? null : _showBatchDeleteDialog,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: _selectedTaskIds.isEmpty
                    ? colorScheme.surfaceContainerHighest
                    : colorScheme.errorContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.delete_outline,
                color: _selectedTaskIds.isEmpty
                    ? colorScheme.outline
                    : colorScheme.error,
                size: 22,
              ),
            ),
          ),
          const Spacer(),
          SpringScale(
            onTap: hasDownloading ? _batchPauseTasks : null,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: hasDownloading
                    ? colorScheme.primaryContainer
                    : colorScheme.surfaceContainerHighest,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.pause,
                color: hasDownloading
                    ? colorScheme.primary
                    : colorScheme.outline,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 12),
          SpringScale(
            onTap: hasPaused ? _batchResumeTasks : null,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: hasPaused
                    ? colorScheme.primaryContainer
                    : colorScheme.surfaceContainerHighest,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.play_arrow,
                color: hasPaused ? colorScheme.primary : colorScheme.outline,
                size: 22,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ========== 筛选辅助 ==========

  static IconData _filterIcon(_FilterType type) {
    switch (type) {
      case _FilterType.all:
        return Icons.list;
      case _FilterType.downloading:
        return Icons.cloud_download_outlined;
      case _FilterType.paused:
        return Icons.pause;
      case _FilterType.completed:
        return Icons.check_circle_outline;
    }
  }

  static String _filterLabel(_FilterType type) {
    switch (type) {
      case _FilterType.all:
        return '全部';
      case _FilterType.downloading:
        return '下载中';
      case _FilterType.paused:
        return '已暂停';
      case _FilterType.completed:
        return '已完成';
    }
  }
}
