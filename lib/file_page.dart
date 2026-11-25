import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:path/path.dart' as p;

import 'components/browse_path.dart';
import 'utils/app_colors.dart';
import 'components/file_list.dart';
import 'components/file_list_row.dart';
import 'components/file_operations.dart';
import 'components/local_video_player.dart';
import 'components/selection_mode_button.dart';
import 'download_task.dart';
import 'engine/download_wrapper_binding.dart';
import 'settings_manager.dart';
import 'task_manager.dart';
import 'utils/file_icon.dart';
import 'utils/format_util.dart';

/// 浏览当前下载目录，通过 Wrapper 读取每一层的直接子项。
class FilePage extends StatefulWidget {
  const FilePage({super.key, this.directory, this.title = '文件', this.ancestors = const [], this.onSelectModeChanged});

  final String? directory;
  final String title;
  final List<String> ancestors;
  final ValueChanged<bool>? onSelectModeChanged;

  @override
  State<FilePage> createState() => _FilePageState();
}

class _FilePageState extends State<FilePage> {
  static const double _buttonHeight = 36;

  List<TaskFile> _files = const [];
  String? _error;
  Map<String, ({int count, int bytes})> _directoryInfo = const {};
  int _loadVersion = 0;
  final TaskManager _tasks = TaskManager.instance;
  final Map<String, DownloadTask> _observedTasks = {};
  Timer? _refreshTimer;
  String? _loadedPath;
  String _query = '';
  FileCategory? _category;
  bool _selecting = false;
  bool _deleting = false;
  final Set<String> _selectedPaths = {};

  void _setSelecting(bool selecting) {
    if (_selecting == selecting) return;
    _selecting = selecting;
    widget.onSelectModeChanged?.call(selecting);
  }

  @override
  void initState() {
    super.initState();
    _tasks.addListener(_onTaskListChanged);
    if (widget.directory == null) SettingsManager.instance.addListener(_onDownloadDirectoryChanged);
    _load();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _tasks.removeListener(_onTaskListChanged);
    if (widget.directory == null) SettingsManager.instance.removeListener(_onDownloadDirectoryChanged);
    for (final DownloadTask task in _observedTasks.values) {
      task.removeListener(_scheduleRefresh);
    }
    super.dispose();
  }

  // 列表通知负责增删和替换，任务自己的通知负责进度变化。
  bool _syncTaskListeners() {
    final Set<String> ids = _files.map((file) => file.taskId).whereType<String>().toSet();
    bool changed = false;
    for (final String id in {..._observedTasks.keys, ...ids}) {
      final DownloadTask? previous = _observedTasks[id];
      final DownloadTask? next = ids.contains(id) ? _tasks.byNaturalKey(id) : null;
      if (identical(previous, next)) continue;
      changed = true;
      previous?.removeListener(_scheduleRefresh);
      if (next == null) {
        _observedTasks.remove(id);
      } else {
        _observedTasks[id] = next;
        next.addListener(_scheduleRefresh);
      }
    }
    return changed;
  }

  void _onDownloadDirectoryChanged() {
    if (_loadedPath == SettingsManager.instance.effectiveDownloadPath) return;
    setState(() {
      _setSelecting(false);
      _selectedPaths.clear();
      _load();
    });
  }

  void _onTaskListChanged() {
    if (_syncTaskListeners()) _scheduleRefresh();
  }

  void _scheduleRefresh() {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    _refreshTimer ??= Timer(const Duration(milliseconds: 500), () {
      _refreshTimer = null;
      if (mounted && ModalRoute.of(context)?.isCurrent != false) {
        setState(() => _load(refreshDirectoryInfo: false));
      }
    });
  }

  void _load({bool refreshDirectoryInfo = true}) {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    final String path = widget.directory ?? SettingsManager.instance.effectiveDownloadPath;
    _loadedPath = path;
    if (path.isEmpty) {
      _error = '下载目录不可用';
      return;
    }
    final DwResult<List<TaskFile>> result = DownloadWrapperBinding.getFiles(path);
    final List<TaskFile>? files = result.data;
    if (files == null) {
      _error = result.message.isEmpty ? '无法读取文件列表' : result.message;
      return;
    }
    _error = null;
    _files = files.toList()
      ..sort((left, right) {
        final leftCreated = left.createdAtMs;
        final rightCreated = right.createdAtMs;
        if (leftCreated != rightCreated) {
          if (leftCreated == null) return 1;
          if (rightCreated == null) return -1;
          return rightCreated.compareTo(leftCreated);
        }
        final byName = left.name.toLowerCase().compareTo(right.name.toLowerCase());
        return byName == 0 ? left.fullPath.compareTo(right.fullPath) : byName;
      });
    _selectedPaths.retainAll(_files.map((file) => file.fullPath).toSet());
    if (_files.isEmpty) {
      _query = '';
      _category = null;
    }
    _syncTaskListeners();
    if (refreshDirectoryInfo) {
      // 刷新期间保留仍存在的目录统计，避免返回时右侧信息先消失再出现。
      final Set<String> paths = _files.where((file) => file.isDirectory).map((file) => file.fullPath).toSet();
      _directoryInfo = {
        for (final entry in _directoryInfo.entries)
          if (paths.contains(entry.key)) entry.key: entry.value,
      };
      unawaited(_loadDirectoryInfo(++_loadVersion));
    }
  }

  Future<void> _loadDirectoryInfo(int version) async {
    for (final TaskFile file in _files.where((file) => file.isDirectory)) {
      if (!mounted || version != _loadVersion) return;
      int count = 0;
      int bytes = 0;
      try {
        // 项目数只算直接子项，大小累计子目录中的普通文件。
        await for (final FileSystemEntity entry in Directory(file.fullPath).list(followLinks: false)) {
          if (!mounted || version != _loadVersion) return;
          count++;
          if (entry is File) {
            bytes += await entry.length();
          } else if (entry is Directory) {
            await for (final FileSystemEntity child in entry.list(recursive: true, followLinks: false)) {
              if (!mounted || version != _loadVersion) return;
              if (child is File) bytes += await child.length();
            }
          }
        }
      } on FileSystemException {
        continue;
      }
      if (!mounted || version != _loadVersion) return;
      final info = (count: count, bytes: bytes);
      if (_directoryInfo[file.fullPath] != info) {
        setState(() => _directoryInfo = {..._directoryInfo, file.fullPath: info});
      }
    }
  }

  Future<void> _openDirectory(TaskFile file) async {
    if (file.fullPath.isEmpty) return;
    await Navigator.of(context).push<void>(
      CupertinoPageRoute<void>(
        builder: (_) => FilePage(
          directory: file.fullPath,
          title: file.name,
          ancestors: [...widget.ancestors, if (widget.directory != null) widget.title],
        ),
      ),
    );
    if (mounted) setState(_load);
  }

  Future<void> _deleteSelected() async {
    final List<TaskFile> selected = _files.where((file) => _selectedPaths.contains(file.fullPath)).toList();
    if (selected.isEmpty || _deleting) return;
    final bool? confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text('删除 ${selected.length} 项？'),
        content: Text(selected.any((file) => file.isDirectory) ? '所选文件夹及其中的内容都会被删除。' : '所选文件将从设备上删除。'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    final List<String> failures = [];
    final String directory = p.normalize(widget.directory ?? SettingsManager.instance.effectiveDownloadPath);
    for (final TaskFile file in selected) {
      final String path = p.normalize(file.fullPath);
      if (!p.isAbsolute(path) || !p.equals(p.dirname(path), directory)) {
        failures.add('${file.name}：位置已变更');
        continue;
      }
      try {
        // 删除符号链接本身，避免递归删除链接指向的目录。
        switch (await FileSystemEntity.type(path, followLinks: false)) {
          case FileSystemEntityType.directory:
            await Directory(path).delete(recursive: true);
          case FileSystemEntityType.file:
            await File(path).delete();
          case FileSystemEntityType.link:
            await Link(path).delete();
          case FileSystemEntityType.notFound:
            break;
          default:
            failures.add('${file.name}：不支持删除此类型');
            continue;
        }
        _selectedPaths.remove(file.fullPath);
      } on FileSystemException catch (error) {
        failures.add('${file.name}：${error.osError?.message ?? '删除失败'}');
      }
    }
    if (!mounted) return;
    setState(() {
      _deleting = false;
      _load();
      if (failures.isEmpty) _setSelecting(false);
    });
    if (failures.isNotEmpty) {
      await showCupertinoDialog<void>(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: Text('${failures.length} 项未删除'),
          content: Text(failures.take(5).join('\n')),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('好'))],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    backgroundColor: AppColors(context).panel,
    navigationBar: CupertinoNavigationBar(
      middle: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: SelectionModeButton(
        selecting: _selecting,
        onPressed: _deleting || (!_selecting && (_files.isEmpty || _error != null))
            ? null
            : () => setState(() {
                _setSelecting(!_selecting);
                _selectedPaths.clear();
              }),
      ),
    ),
    child: SafeArea(
      // 主导航栏隐藏时，操作区保留底部安全距离。
      bottom: widget.directory != null || _selecting,
      child: Padding(
        padding: EdgeInsets.only(top: 12, bottom: _selecting ? 0 : 4),
        child: Column(
          children: [
            Expanded(
              child: _error != null || _files.isEmpty
                  ? FileList(
                      itemCount: 0,
                      itemBuilder: (_, _) => const SizedBox.shrink(),
                      emptyMessage: _error ?? '暂无文件',
                      onRefresh: _refreshFiles,
                    )
                  : _buildFileList(),
            ),
            if (widget.directory != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: BrowsePath([...widget.ancestors, widget.title]),
              ),
            if (_selecting)
              Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _buildSelectionBar(context)),
          ],
        ),
      ),
    ),
  );

  Future<void> _refreshFiles() async {
    if (!mounted || _deleting) return;
    setState(_load);
  }

  Future<void> _playFile(TaskFile file) async {
    final String? error = await LocalVideoPlayer.open(
      context,
      file,
      taskKey: file.taskId == null ? null : _tasks.byNaturalKey(file.taskId!)?.key,
    );
    if (!mounted) return;
    if (error == null) {
      setState(() => _load(refreshDirectoryInfo: false));
      return;
    }
    await showCupertinoDialog<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(error),
        actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('好'))],
      ),
    );
  }

  Widget _buildFileList() {
    final List<TaskFile> visible = _files
        .where(
          (file) =>
              (_category == null || FileCategory.of(file) == _category) && file.name.toLowerCase().contains(_query),
        )
        .toList();
    return IgnorePointer(
      ignoring: _deleting,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FileOperations(
              files: _files,
              category: _category,
              onQueryChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
              onCategoryChanged: (value) => setState(() => _category = value),
              secondaryLabel: _selecting ? '全不选' : null,
              onSelectAll: visible.isEmpty
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedPaths.addAll(visible.map((file) => file.fullPath)));
                    },
              onSecondary: _selectedPaths.isEmpty
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      setState(_selectedPaths.clear);
                    },
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: FileList(
              fullWidth: true,
              itemCount: visible.length,
              onRefresh: _refreshFiles,
              itemBuilder: (_, index) {
                final TaskFile file = visible[index];
                final info = _directoryInfo[file.fullPath];
                final bool checked = _selectedPaths.contains(file.fullPath);
                void toggle() {
                  HapticFeedback.selectionClick();
                  setState(() {
                    if (!_selectedPaths.remove(file.fullPath)) _selectedPaths.add(file.fullPath);
                  });
                }

                return FileListRow(
                  key: ValueKey(file.fullPath),
                  fullWidth: true,
                  name: file.name,
                  file: file,
                  isDirectory: file.isDirectory,
                  metadata: file.isDirectory
                      ? (info == null ? null : '${info.count} 项 · ${FormatUtil.size(info.bytes)}')
                      : FormatUtil.size(file.totalSize),
                  showProgress: !_selecting && file.taskId != null,
                  checked: checked,
                  onToggle: _selecting ? toggle : null,
                  onLongPress: _selecting
                      ? null
                      : () {
                          HapticFeedback.mediumImpact();
                          setState(() {
                            _setSelecting(true);
                            _selectedPaths.add(file.fullPath);
                          });
                        },
                  onTap: _selecting
                      ? toggle
                      : file.isDirectory
                      ? () => _openDirectory(file)
                      : FileIcon.kindOf(file.name) == 'video'
                      ? () => _playFile(file)
                      : null,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionBar(BuildContext context) {
    final AppColors colors = AppColors(context);
    final bool canDelete = !_deleting && _selectedPaths.isNotEmpty && _error == null;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '已选 ${_selectedPaths.length} 项',
              style: CupertinoTheme.of(context).textTheme.textStyle.copyWith(color: colors.secondary, fontSize: 13),
            ),
          ),
          CupertinoButton(
            minimumSize: const Size(44, 44),
            padding: EdgeInsets.zero,
            onPressed: canDelete
                ? () {
                    HapticFeedback.mediumImpact();
                    _deleteSelected();
                  }
                : null,
            child: Container(
              constraints: const BoxConstraints(minHeight: _buttonHeight),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: colors.panel, borderRadius: BorderRadius.circular(20)),
              child: Align(
                alignment: Alignment.center,
                widthFactor: 1,
                heightFactor: 1,
                child: _deleting
                    ? const CupertinoActivityIndicator()
                    : Text(
                        '删除',
                        style: TextStyle(
                          color: canDelete ? colors.destructive : colors.disabled,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
