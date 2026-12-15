import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:path/path.dart' as p;

import 'components/file_import_card.dart';
import 'components/file_operations.dart';
import 'components/file_segment_bar.dart';
import 'components/list_selection_checkbox.dart';
import 'components/local_image_viewer.dart';
import 'components/sort_menu_item.dart';
import 'components/local_video_player.dart';
import 'components/middle_ellipsis_text.dart';

import 'engine/download_wrapper_binding.dart';
import 'mobile/file_import.dart';
import 'settings_manager.dart';
import 'task_manager.dart';
import 'utils/app_colors.dart';
import 'utils/file_icon.dart';
import 'utils/format_util.dart';

/// 浏览当前下载目录，通过 Wrapper 读取每一层的直接子项。
class FileCompactPage extends StatefulWidget {
  const FileCompactPage({
    super.key,
    this.directory,
    this.readFiles = DownloadWrapperBinding.getFiles,
    this.title = '文件',
    this.showRootTitle = true,
    this.onSelectModeChanged,
    this.bottomBar,
    this.bottomBarHeight = 0,
  });

  final String? directory;
  final DwResult<List<TaskFile>> Function(String) readFiles;
  final String title;
  final bool showRootTitle;
  final ValueChanged<bool>? onSelectModeChanged;
  final GlassTabBar? bottomBar;
  final double bottomBarHeight;

  @override
  State<FileCompactPage> createState() => _FileCompactPageState();
}

enum _FileSort {
  created('创建时间'),
  name('文件名'),
  size('文件大小');

  const _FileSort(this.label);
  final String label;
}

typedef _DirectoryInfo = ({int count, int bytes});
typedef _FileRowData = ({TaskFile file, _DirectoryInfo? info});

class _FileCompactPageState extends State<FileCompactPage> {
  static const double _trailingSize = 44;

  List<TaskFile> _files = const [];
  String? _error;
  // 只有关联下载任务的文件和等待目录统计的文件夹需要独立更新。
  final _liveRows = <String, ValueNotifier<_FileRowData>>{};
  int _loadVersion = 0;
  final TaskManager _tasks = TaskManager.instance;
  List<Listenable> _sources = const [];
  Listenable? _observedTasks;
  Timer? _refreshTimer;
  String? _loadedPath;
  String _query = '';
  bool _searching = false;
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  _FileSort _sort = _FileSort.created;
  bool _ascending = false;
  FileCategory? _category;
  bool _selecting = false;
  final _scroll = ScrollController();
  bool _deleting = false;
  final Set<String> _selectedPaths = {};

  void _setSelecting(bool selecting) {
    if (_selecting == selecting) return;
    if (selecting) _searchFocus.unfocus();
    _selecting = selecting;
    widget.onSelectModeChanged?.call(selecting);
  }

  @override
  void initState() {
    super.initState();
    FileImport.instance.busy.addListener(_importChanged);
    _tasks.addListener(_onTaskListChanged);
    if (widget.directory == null) SettingsManager.instance.addListener(_onDownloadDirectoryChanged);
    _load();
  }

  @override
  void dispose() {
    for (final row in _liveRows.values) {
      row.dispose();
    }
    _scroll.dispose();
    _searchFocus.dispose();
    _searchController.dispose();
    _refreshTimer?.cancel();
    FileImport.instance.busy.removeListener(_importChanged);
    _tasks.removeListener(_onTaskListChanged);
    if (widget.directory == null) SettingsManager.instance.removeListener(_onDownloadDirectoryChanged);
    _observedTasks?.removeListener(_scheduleRefresh);
    super.dispose();
  }

  void _importChanged() {
    if (FileImport.instance.busy.value) {
      setState(() {});
    } else {
      _load();
    }
  }

  Future<void> _importFiles() async {
    final folder = await chooseImportType(context);
    if (folder == null || !mounted) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    await FileImport.instance.start(SettingsManager.instance.effectiveDownloadPath, folder: folder);
  }

  void _syncTaskListeners() {
    final ids = _files.map((file) => file.taskId).whereType<String>().toSet();
    final matching = _tasks.tasks.where((task) => ids.contains(task.key?.naturalKey)).toList();
    if (listEquals(_sources, matching)) return;
    _observedTasks?.removeListener(_scheduleRefresh);
    _sources = matching;
    _observedTasks = Listenable.merge(matching)..addListener(_scheduleRefresh);
  }

  void _onDownloadDirectoryChanged() {
    if (_loadedPath == SettingsManager.instance.effectiveDownloadPath) return;
    _setSelecting(false);
    _selectedPaths.clear();
    _load();
  }

  void _onTaskListChanged() {
    _syncTaskListeners();
    _scheduleRefresh();
  }

  void _scheduleRefresh() {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
    _refreshTimer ??= Timer(const Duration(milliseconds: 500), () {
      _refreshTimer = null;
      if (mounted && ModalRoute.of(context)?.isCurrent != false) {
        _load(refreshDirectoryInfo: false);
      }
    });
  }

  void _load({bool refreshDirectoryInfo = true}) {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    final String path = widget.directory ?? SettingsManager.instance.effectiveDownloadPath;
    _loadedPath = path;
    final result = path.isEmpty ? null : widget.readFiles(path);
    final files = result?.data;
    if (files == null) {
      setState(
        () => _error = result == null
            ? '下载目录不可用'
            : result.message.isEmpty
            ? '无法读取文件列表'
            : result.message,
      );
      return;
    }
    final next = files
        .where(
          (file) => file.isDirectory || !file.name.startsWith('.leopard-import-') || !file.name.endsWith('.partial'),
        )
        .toList();
    if (!refreshDirectoryInfo && _error == null && _sameListing(next)) {
      _files = next;
      for (final file in next) {
        final row = _liveRows[file.fullPath];
        if (row == null) continue;
        final old = row.value.file;
        if (file.totalDone != old.totalDone ||
            file.totalSize != old.totalSize ||
            file.prioritize != old.prioritize ||
            file.playbackPositionMs != old.playbackPositionMs ||
            file.playbackDurationMs != old.playbackDurationMs ||
            !listEquals(file.segments, old.segments)) {
          row.value = (file: file, info: row.value.info);
        }
      }
      return;
    }

    final directories = {
      for (final file in next)
        if (file.isDirectory) file.fullPath,
    };
    final rescan =
        refreshDirectoryInfo ||
        !setEquals(directories, {
          for (final file in _files)
            if (file.isDirectory) file.fullPath,
        });
    setState(() {
      _error = null;
      _files = next;
      _selectedPaths.retainAll(_files.map((file) => file.fullPath).toSet());
      if (_files.isEmpty) _category = null;
      // 手动刷新时复用已完成的统计，避免信息闪烁。
      final previous = Map.of(_liveRows);
      _liveRows.clear();
      for (final file in _files) {
        if (!file.isDirectory && file.taskId == null) continue;
        final old = previous[file.fullPath]?.value;
        final info = file.isDirectory ? old?.info : null;
        _liveRows[file.fullPath] = ValueNotifier<_FileRowData>((file: file, info: info));
      }
      for (final row in previous.values) {
        row.dispose();
      }
      _syncTaskListeners();
    });
    if (rescan) unawaited(_loadDirectoryInfo(++_loadVersion));
  }

  // 下载写入会改变修改时间。仅影响排序、分类和静态行的变化才需要重建页面。
  bool _sameListing(List<TaskFile> next) {
    if (next.length != _files.length) return false;
    for (var i = 0; i < next.length; i++) {
      final old = _files[i];
      final file = next[i];
      if (file.fullPath != old.fullPath ||
          file.name != old.name ||
          file.isDirectory != old.isDirectory ||
          file.taskId != old.taskId ||
          file.fileIndex != old.fileIndex ||
          (_sort == _FileSort.created && file.createdAtMs != old.createdAtMs) ||
          (_sort == _FileSort.size && file.totalSize != old.totalSize)) {
        return false;
      }
      if (!_liveRows.containsKey(file.fullPath) &&
          (file.totalSize != old.totalSize ||
              file.playbackPositionMs != old.playbackPositionMs ||
              file.playbackDurationMs != old.playbackDurationMs)) {
        return false;
      }
    }
    return true;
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
      final row = _liveRows[file.fullPath];
      if (row == null || row.value.info == info) continue;
      row.value = (file: row.value.file, info: info);
      if (_sort == _FileSort.size) setState(() {});
    }
  }

  Future<void> _openDirectory(TaskFile file) async {
    if (file.fullPath.isEmpty) return;
    await Navigator.of(context).push<void>(
      CupertinoPageRoute<void>(
        builder: (_) => FileCompactPage(directory: file.fullPath, title: file.name, readFiles: widget.readFiles),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _deleteSelected() =>
      _deleteFiles(_files.where((file) => _selectedPaths.contains(file.fullPath)).toList());

  Future<void> _deleteFiles(List<TaskFile> selected) async {
    if (selected.isEmpty || _deleting || FileImport.instance.busy.value) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    final bool? confirmed = await GlassDialog.show<bool>(
      context: context,
      title: '删除 ${selected.length} 项？',
      message: selected.any((file) => file.isDirectory) ? '所选文件夹及其中的内容都会被删除。' : '所选文件将从设备上删除。',
      actions: [
        GlassDialogAction(label: '取消', onPressed: () => navigator.pop(false)),
        GlassDialogAction(label: '删除', isDestructive: true, onPressed: () => navigator.pop(true)),
      ],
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
    _deleting = false;
    if (failures.isEmpty && _selecting) _setSelecting(false);
    _load();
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
  Widget build(BuildContext context) {
    final safeArea = MediaQuery.paddingOf(context);
    final visible = _files
        .where(
          (file) =>
              (_category == null || FileCategory.of(file) == _category) && file.name.toLowerCase().contains(_query),
        )
        .toList();
    visible.sort(_compareFiles);
    final desktop = SettingsManager.instance.isDesktop;
    final filterHeight = 40.0 + MediaQuery.textScalerOf(context).scale(14);
    final allSelected = visible.isNotEmpty && visible.every((file) => _selectedPaths.contains(file.fullPath));
    final selectionLabel = allSelected ? '取消全选' : '全选';
    final appBar = GlassAppBar(
      surfaceStyle: GlassAppBarSurfaceStyle.fullBlur,
      automaticSurfaceVisibility: false,
      leading: widget.directory == null || _searching || _selecting
          ? null
          : GlassIconButton(
              icon: const Icon(CupertinoIcons.back),
              semanticLabel: '返回',
              onPressed: () => Navigator.maybePop(context),
            ),
      centerTitle: false,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(filterHeight),
        child: SizedBox(
          height: filterHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FileCategoryFilters(
                files: _files,
                category: _category,
                onCategoryChanged: (value) => setState(() => _category = value),
              ),
            ),
          ),
        ),
      ),
      actions: [
        if (_selecting) ...[
          Expanded(child: _headerTitle('已选 ${_selectedPaths.length} 项')),
          GlassButton.custom(
            height: 44,
            shape: const LiquidRoundedRectangle(borderRadius: 22),
            label: selectionLabel,
            enabled: !_deleting && visible.isNotEmpty,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                final paths = visible.map((file) => file.fullPath);
                if (allSelected) {
                  _selectedPaths.removeAll(paths);
                } else {
                  _selectedPaths.addAll(paths);
                }
              });
            },
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(selectionLabel)),
          ),
          GlassIconButton(
            icon: const Icon(CupertinoIcons.xmark),
            semanticLabel: '退出选择模式',
            onPressed: _deleting ? null : _exitSelection,
          ),
        ] else if (_searching) ...[
          Expanded(
            child: GlassSearchBar(
              controller: _searchController,
              focusNode: _searchFocus,
              showsCancelButton: true,
              cancelButtonAlwaysVisible: true,
              cancelButtonSemanticLabel: '关闭搜索',
              onCancel: _closeSearch,
              placeholder: '搜索文件名',
              onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
              onSubmitted: (_) => _searchFocus.unfocus(),
            ),
          ),
        ] else ...[
          Expanded(
            child: widget.directory == null && widget.showRootTitle
                ? _headerTitle(widget.title)
                : const SizedBox.shrink(),
          ),
          GlassIconButton(
            icon: const Icon(CupertinoIcons.search),
            semanticLabel: '搜索文件名',
            onPressed: () {
              setState(() => _searching = true);
              _searchFocus.requestFocus();
            },
          ),
          GlassPullDownButton(
            icon: const Icon(CupertinoIcons.ellipsis),
            semanticLabel: '更多操作',
            menuWidth: desktop ? 180 : 250,
            menuBorderRadius: desktop ? 10 : 32,
            items: [
              GlassMenuItem(
                height: desktop ? 34 : 44,
                iconSize: desktop ? 16 : 20,
                titleStyle: desktop ? const TextStyle(fontSize: 13) : null,
                icon: const Icon(CupertinoIcons.checkmark_alt_circle),
                title: '选择',
                enabled: !_deleting && _files.isNotEmpty && _error == null,
                onTap: () {
                  HapticFeedback.mediumImpact();
                  setState(() => _setSelecting(true));
                },
              ),
              if (Platform.isAndroid || Platform.isIOS)
                GlassMenuItem(
                  icon: const Icon(CupertinoIcons.square_arrow_down),
                  title: '导入',
                  enabled:
                      !_deleting &&
                      !FileImport.instance.busy.value &&
                      SettingsManager.instance.effectiveDownloadPath.isNotEmpty,
                  onTap: _importFiles,
                ),
              GlassMenuItem(
                height: desktop ? 34 : 44,
                iconSize: desktop ? 16 : 20,
                titleStyle: desktop ? const TextStyle(fontSize: 13) : null,
                icon: const Icon(CupertinoIcons.arrow_clockwise),
                title: '刷新',
                enabled: !_deleting,
                onTap: _refreshFiles,
              ),
              const GlassMenuDivider(),
              for (final mode in _FileSort.values) _buildSortMenuItem(mode),
            ],
          ),
        ],
      ],
    );
    final topInset = safeArea.top + appBar.preferredSize.height + 12;
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final showFolderInfo = widget.directory != null && !_selecting && !keyboardVisible;
    final showDelete = _selecting && !keyboardVisible;
    final bottomBar = _selecting || keyboardVisible ? null : widget.bottomBar;
    final bottomInset =
        MediaQuery.viewPaddingOf(context).bottom +
        (showFolderInfo || showDelete ? _selectionBarHeight + 24 : (bottomBar?.preferredSize.height ?? 0) + 8);
    final list = _buildFileList(_error == null ? visible : const [], topInset: topInset, bottomInset: bottomInset);
    return PopScope(
      canPop: !_selecting && !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _deleting) return;
        if (_selecting) {
          _exitSelection();
        } else if (_searching) {
          _closeSearch();
        }
      },
      child: GlassScaffold(
        backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
        appBar: appBar,
        bottomBar: bottomBar,
        resizeToAvoidBottomInset: true,
        bodyOverlays: [
          if (showFolderInfo || showDelete)
            Positioned(
              left: 16,
              right: 16,
              bottom: safeArea.bottom + 8,
              child: _buildFolderBar(context, visible.length),
            ),
        ],
        body: list,
      ),
    );
  }

  Widget _headerTitle(String title) => Semantics(
    header: true,
    child: Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
    ),
  );

  void _closeSearch() {
    if (_searchController.text.isNotEmpty) _searchController.clear();
    setState(() {
      _searching = false;
      _query = '';
    });
  }

  int _compareFiles(TaskFile left, TaskFile right) {
    final leftValue = _sort == _FileSort.created
        ? left.createdAtMs
        : left.isDirectory
        ? _liveRows[left.fullPath]?.value.info?.bytes
        : left.totalSize;
    final rightValue = _sort == _FileSort.created
        ? right.createdAtMs
        : right.isDirectory
        ? _liveRows[right.fullPath]?.value.info?.bytes
        : right.totalSize;
    final byName = left.name.toLowerCase().compareTo(right.name.toLowerCase());
    int order;
    if (_sort == _FileSort.name) {
      order = byName;
    } else {
      if (leftValue == null && rightValue != null) return 1;
      if (rightValue == null && leftValue != null) return -1;
      order = (leftValue ?? 0).compareTo(rightValue ?? 0);
    }
    if (order != 0) return _ascending ? order : -order;
    return byName != 0 ? byName : left.fullPath.compareTo(right.fullPath);
  }

  GlassMenuItem _buildSortMenuItem(_FileSort mode) {
    final selected = _sort == mode;
    return sortMenuItem(
      desktop: SettingsManager.instance.isDesktop,
      title: mode.label,
      selected: selected,
      ascending: _ascending,
      onChanged: (next) => setState(() {
        _sort = mode;
        _ascending = next;
      }),
    );
  }

  /// 刷新文件
  Future<void> _refreshFiles() async {
    if (!mounted || _deleting) return;
    _load();
  }

  Future<void> _viewImage(TaskFile file, List<TaskFile> visible) async {
    _searchFocus.unfocus();
    // 保留当前筛选和排序，进度变化不会重建列表，点击时再取各行的最新状态。
    final gallery = [for (final item in visible) _liveRows[item.fullPath]?.value.file ?? item];
    await LocalImageViewer.open(context, file, gallery: gallery);
    if (mounted) _load(refreshDirectoryInfo: false);
  }

  /// 播放文件
  Future<void> _playFile(TaskFile file) async {
    final String? error = await LocalVideoPlayer.open(
      context,
      file,
      playlist: _files.toList()..sort(_compareFiles),
      taskKeyFor: (item) => item.taskId == null ? null : _tasks.byNaturalKey(item.taskId!)?.key,
    );
    if (!mounted) return;
    if (error == null) {
      _load(refreshDirectoryInfo: false);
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

  /// 文件列表
  Widget _buildFileList(List<TaskFile> visible, {required double topInset, required double bottomInset}) {
    return IgnorePointer(
      ignoring: _deleting,
      child: CustomScrollView(
        controller: _scroll,
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        slivers: [
          SliverToBoxAdapter(child: SizedBox(height: topInset)),
          CupertinoSliverRefreshControl(onRefresh: _refreshFiles),
          const SliverToBoxAdapter(child: FileImportCard()),
          if (visible.isNotEmpty) ...[
            SliverList.separated(
              separatorBuilder: (context, _) =>
                  GlassDivider(height: 0.5, indent: 52, endIndent: 8, color: AppColors(context).separator),
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final file = visible[index];
                final row = _liveRows[file.fullPath];
                if (row == null) return _buildFileRow(context, file, visible);
                return ValueListenableBuilder<_FileRowData>(
                  valueListenable: row,
                  builder: (context, data, _) => _buildFileRow(context, data.file, visible, data.info),
                );
              },
            ),
            SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
          ],
        ],
      ),
    );
  }

  /// 文件列表项
  Widget _buildFileRow(BuildContext context, TaskFile file, List<TaskFile> visible, [_DirectoryInfo? info]) {
    final bool checked = _selectedPaths.contains(file.fullPath);
    void toggle() {
      HapticFeedback.selectionClick();
      setState(() {
        if (!_selectedPaths.remove(file.fullPath)) _selectedPaths.add(file.fullPath);
      });
    }

    final colors = AppColors(context);
    final kind = FileIcon.kindOf(file.name);
    final iconKind = file.isDirectory ? 'folder' : (kind == 'folder' ? 'unknown' : kind);
    final metadata = file.isDirectory
        ? (info == null ? null : '${info.count} 项 · ${FormatUtil.size(info.bytes)}')
        : FormatUtil.size(file.totalSize);
    final downloaded = file.totalDone;
    final showProgress =
        !_selecting &&
        file.taskId != null &&
        downloaded != null &&
        file.totalSize > 0 &&
        downloaded < file.totalSize &&
        file.prioritize != 0;
    final duration = file.playbackDurationMs;
    final playback = duration > 0
        ? '已播 ${(100 * file.playbackPositionMs.clamp(0, duration) / duration).round()}%'
        : null;
    return ColoredBox(
      key: ValueKey(file.fullPath),
      color: _selecting && checked ? colors.selectedRowFill : CupertinoColors.transparent,
      child: GlassListTile(
        semanticsChecked: _selecting ? checked : null,
        allowsFullSwipe: false,
        trailingSwipeActions: _selecting || FileImport.instance.busy.value
            ? null
            : [
                GlassSwipeAction(
                  icon: const Icon(CupertinoIcons.trash),
                  label: const Text('删除'),
                  isDestructive: true,
                  onTap: () => _deleteFiles([file]),
                ),
              ],
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: FileIcon.build(iconKind, colors, size: 36),
        title: MiddleEllipsisText(file.name, style: colors.itemNameStyle),
        subtitle: metadata != null || playback != null || showProgress
            ? Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Row(
                  spacing: 6,
                  children: [
                    if (metadata != null)
                      Flexible(
                        child: Text(
                          metadata,
                          style: colors.itemMetadataStyle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    if (playback != null)
                      Flexible(
                        child: Text(
                          playback,
                          style: colors.itemMetadataStyle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    if (showProgress) ...[
                      Text(
                        FormatUtil.fileProgress(downloaded, file.totalSize),
                        style: colors.itemMetadataStyle,
                        maxLines: 1,
                      ),
                      Expanded(child: FileSegmentBar(file: file)),
                    ],
                  ],
                ),
              )
            : null,
        trailing: SizedBox.square(
          dimension: _trailingSize,
          child: _selecting
              ? Center(
                  child: ListSelectionIcon(
                    value: checked,
                    activeColor: CupertinoColors.systemBlue.resolveFrom(context),
                  ),
                )
              : file.isDirectory
              ? Center(child: Icon(CupertinoIcons.chevron_right, size: 16, color: colors.secondary))
              : null,
        ),
        onTap: _selecting
            ? toggle
            : file.isDirectory
            ? () => unawaited(_openDirectory(file))
            : LocalImageViewer.supportsFile(file)
            ? () => unawaited(_viewImage(file, visible))
            : LocalVideoPlayer.supportsFile(file)
            ? () => unawaited(_playFile(file))
            : null,
        onLongPress: _selecting
            ? null
            : () {
                HapticFeedback.mediumImpact();
                setState(() {
                  _setSelecting(true);
                  _selectedPaths.add(file.fullPath);
                });
              },
      ),
    );
  }

  void _exitSelection() {
    HapticFeedback.mediumImpact();
    setState(() {
      _setSelecting(false);
      _selectedPaths.clear();
    });
  }

  static const double _selectionBarHeight = 44;

  Widget _buildFolderBar(BuildContext context, int visibleCount) {
    final colors = AppColors(context);
    final canDelete = !_deleting && !FileImport.instance.busy.value && _selectedPaths.isNotEmpty && _error == null;
    final directory = widget.directory;
    final root = SettingsManager.instance.effectiveDownloadPath;
    final relative = directory == null
        ? null
        : root.isNotEmpty && p.isWithin(root, directory)
        ? p.relative(directory, from: root)
        : widget.title;
    return GlassContainer(
      height: _selectionBarHeight,
      shape: const LiquidRoundedRectangle(borderRadius: 22),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      alignment: Alignment.center,
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: relative == null
                ? const SizedBox.shrink()
                : Text(
                    '路径：$relative',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.secondary, fontSize: 12),
                  ),
          ),
          if (_selecting)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              onPressed: canDelete
                  ? () {
                      HapticFeedback.mediumImpact();
                      _deleteSelected();
                    }
                  : null,
              child: _deleting
                  ? const CupertinoActivityIndicator()
                  : Text(
                      '删除所选',
                      style: TextStyle(
                        color: canDelete ? colors.destructive : colors.disabled,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            )
          else if (_error == null)
            Text('$visibleCount 项', style: TextStyle(color: colors.secondary, fontSize: 12)),
        ],
      ),
    );
  }
}
