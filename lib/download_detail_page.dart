import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, HapticFeedback;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'components/chart/download_speed_chart.dart';
import 'components/delete_tasks_dialog.dart';
import 'components/http_parts_card.dart';
import 'components/local_image_viewer.dart';
import 'components/local_video_player.dart';
import 'components/mobile_download_confirmation.dart';
import 'components/task_status_row.dart';
import 'download_task.dart';
import 'engine/download_task_handler.dart';
import 'engine/download_wrapper_binding.dart';
import 'log_manager.dart';
import 'pages/desktop/feedback.dart';
import 'pages/desktop/task_inspector.dart';
import 'pages/desktop/task_files.dart';
import 'task_status.dart';
import 'torrent_file_page.dart';
import 'utils/app_colors.dart';
import 'utils/file_icon.dart';
import 'utils/format_util.dart';

class DownloadDetailPage extends StatefulWidget {
  const DownloadDetailPage({super.key, required this.task, this.onDeleted, this.onCollapse, this.openFiles = false});
  final VoidCallback? onCollapse;
  final bool openFiles;
  final DownloadTask task;
  final VoidCallback? onDeleted;

  @override
  State<DownloadDetailPage> createState() => _DownloadDetailPageState();
}

class _DownloadDetailPageState extends State<DownloadDetailPage> {
  static const _controlRadius = 10.0;
  static const _controlShape = LiquidRoundedRectangle(borderRadius: _controlRadius);

  TaskSnapshot? _detail;
  late TaskStatus _loadedStatus;
  late int _selectedTab = widget.openFiles ? 1 : 0;
  bool _busy = false;
  Timer? _fileRefresh;
  final _fileState = ValueNotifier<({List<TaskFile> files, String? error})>((files: const [], error: null));
  List<TaskFile> get _files => _fileState.value.files;

  TaskFile? get _firstVideo => _files
      .where((file) => LocalVideoPlayer.supportsFile(file) && file.name.toLowerCase().endsWith('.mp4'))
      .firstOrNull;
  VoidCallback? _dismissToast;
  Timer? _copyToastTimer;

  @override
  void initState() {
    super.initState();
    widget.task.addListener(_onTaskChanged);
    _loadDetail();
  }

  @override
  void didUpdateWidget(covariant DownloadDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.task, widget.task)) return;
    oldWidget.task.removeListener(_onTaskChanged);
    widget.task.addListener(_onTaskChanged);
    _fileRefresh?.cancel();
    _fileRefresh = null;
    _detail = null;
    _fileState.value = (files: const [], error: null);
    _loadDetail();
  }

  bool get _showFiles => _selectedTab == 1;

  void _selectTab(int index) {
    if (_selectedTab == index) return;
    if (widget.onCollapse == null) HapticFeedback.selectionClick();
    setState(() {
      _selectedTab = index;
      if (_showFiles) _loadDetail();
    });
  }

  void _onTaskChanged() {
    final task = widget.task;
    final snapshot = task.latestSnapshot;
    final metadataArrived = _files.isEmpty && (_detail?.totalSize ?? 0) <= 0 && task.totalSize > 0;
    if (snapshot != null && snapshot.modifiedAtMs >= (_detail?.modifiedAtMs ?? 0)) {
      _detail = snapshot;
    }
    // 进度与速度由下方的局部监听刷新。只有状态切换和文件信息变化需要更新操作区。
    final key = task.key;
    final canQuery = key != null && key.keyType != kKeyTypeLocal && task.taskStatus != TaskStatus.deleting;
    if (_loadedStatus != task.taskStatus || (canQuery && metadataArrived)) {
      setState(_loadDetail);
    } else if (_showFiles && canQuery) {
      _fileRefresh ??= Timer(const Duration(milliseconds: 500), () {
        _fileRefresh = null;
        if (!mounted || !_showFiles) return;
        // 文件进度不影响页签和导航。只有播放入口出现或消失时才更新上方操作区。
        final playable = widget.onCollapse == null && _firstVideo != null;
        _loadDetail();
        if (widget.onCollapse == null && playable != (_firstVideo != null)) setState(() {});
      });
    }
  }

  void _loadDetail() {
    _fileRefresh?.cancel();
    _fileRefresh = null;
    _loadedStatus = widget.task.taskStatus;
    final TaskKey? key = widget.task.key;
    if (key == null || key.keyType == kKeyTypeLocal || _loadedStatus == TaskStatus.deleting) return;

    final DwResult<TaskDetails> result = DownloadWrapperBinding.getTask(key);
    final TaskDetails? data = result.data;
    if (data == null) {
      final message = result.message.isEmpty ? '获取任务详情失败' : result.message;
      if (_fileState.value.error != message) {
        LogManager.instance.w('详情查询失败 文件=${widget.task.name} code=${result.code} $message');
      }
      _fileState.value = (files: _files, error: message);
      return;
    }
    _detail = data.snapshot;
    // 文件树、首个可播放文件和播放列表共用同一份选择结果，保留种子原始索引。
    final files = key.keyType == kKeyTypeBt
        ? data.files.where((file) => (file.prioritize ?? 0) > 0).toList(growable: false)
        : data.files;
    _fileState.value = (files: files, error: null);
  }

  @override
  void dispose() {
    widget.task.removeListener(_onTaskChanged);
    _fileRefresh?.cancel();
    _fileState.dispose();
    _hideToast();
    super.dispose();
  }

  TaskStatus _currentStatus(DownloadTask task) {
    if (task.taskStatus == TaskStatus.deleting) return TaskStatus.deleting;
    final TaskSnapshot? detail = _detail;
    return detail != null && detail.modifiedAtMs > task.modifiedAtMs ? detail.status : task.taskStatus;
  }

  Future<void> _toggleDownload() async {
    setState(() => _busy = true);
    try {
      final task = widget.task;
      final bool paused = _currentStatus(task) == TaskStatus.paused;
      if (paused && (!await confirmMobileDownload(context) || !mounted)) return;
      final String? error = paused
          ? await DownloadTaskHandler.instance.resumeTask(task)
          : await DownloadTaskHandler.instance.pauseTask(task);
      if (error != null && mounted) await _showError(error);
    } catch (error) {
      if (mounted) await _showError('$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showError(String message) async {
    if (widget.onCollapse != null) {
      desktopError(context, message);
      return;
    }
    await showCupertinoDialog<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('操作失败'),
        content: Text(message),
        actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('好'))],
      ),
    );
  }

  Future<void> _deleteTask() async {
    final deleteFiles = await confirmTaskDeletion(context, 1);
    if (deleteFiles == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final String? error = await DownloadTaskHandler.instance.deleteTask(widget.task, deleteFiles: deleteFiles);
      if (!mounted) return;
      if (error != null) {
        await _showError(error);
        return;
      }
      widget.onDeleted?.call();
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) await _showError('$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _control(IconData icon, String title, VoidCallback? action, {bool destructive = false}) {
    final colors = AppColors(context);
    final enabledColor = destructive ? colors.destructive : colors.action;
    final iconColor = action == null ? colors.disabled : enabledColor;
    final labelColor = action == null
        ? colors.disabled
        : destructive
        ? colors.destructive
        : colors.actionLabel;
    return GlassButton.custom(
      size: GlassButtonSize.medium,
      height: 44,
      shape: _controlShape,
      label: title,
      enabled: action != null,
      onTap: () {
        HapticFeedback.mediumImpact();
        action?.call();
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(width: 6),
          Text(
            title,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: labelColor),
          ),
        ],
      ),
    );
  }

  void _hideToast() {
    _copyToastTimer?.cancel();
    _dismissToast?.call();
    _dismissToast = null;
  }

  Future<void> _copyValue(String value) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (!mounted) return;
      // 重复复制时延长同一条提示，页面退出时一起移除。
      _copyToastTimer?.cancel();
      _dismissToast ??= GlassToast.show(context, message: '已复制', duration: Duration.zero, dismissible: false);
      _copyToastTimer = Timer(const Duration(seconds: 2), _hideToast);
    } catch (error) {
      if (!mounted) return;
      if (widget.onCollapse != null) {
        desktopError(context, '复制失败', error);
      } else {
        await _showError('复制失败：$error');
      }
    }
  }

  Widget _row(BuildContext context, String label, String value, {bool copyable = false}) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 30),
    child: Row(
      children: [
        SizedBox(
          width: MediaQuery.textScalerOf(context).scale(84),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppColors(context).secondary, fontSize: 14, fontWeight: FontWeight.w500),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
        if (copyable)
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 30),
            foregroundColor: AppColors(context).secondary,
            onPressed: () {
              HapticFeedback.selectionClick();
              _copyValue(value);
            },
            child: Icon(CupertinoIcons.doc_on_doc, size: 18, semanticLabel: '复制$label'),
          ),
      ],
    ),
  );

  void _viewImage(TaskFile file) {
    unawaited(LocalImageViewer.open(context, file, gallery: _files));
  }

  Future<void> _playFile(TaskFile file) async {
    final String? error = await LocalVideoPlayer.open(
      context,
      file,
      playlist: _files,
      taskKeyFor: (_) => widget.task.key,
    );
    if (!mounted) return;
    if (error == null) {
      setState(_loadDetail);
    } else {
      await _showError(error);
    }
  }

  Widget? _fileAction(TaskFile file) {
    final int? done = file.totalDone;
    if (done == null || done >= file.totalSize) return null;
    final key = widget.task.key;
    if (key == null ||
        key.keyType != kKeyTypeBt ||
        !DownloadWrapperBinding.supportsFilePriority ||
        file.fileIndex < 0 ||
        file.prioritize == null) {
      return null;
    }

    final selected = file.prioritize! > 0;
    final compact = widget.onCollapse != null;
    return SizedBox.square(
      dimension: compact ? 26 : 44,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: _busy ? null : () => _updateFileSelection(key, file.fileIndex, selected: !selected),
        child: Icon(
          selected ? CupertinoIcons.nosign : CupertinoIcons.arrow_down_circle,
          size: compact ? 15 : null,
          color: selected ? AppColors(context).secondary : null,
          semanticLabel: selected ? '取消下载' : '加入下载',
        ),
      ),
    );
  }

  Future<void> _updateFileSelection(TaskKey key, int index, {required bool selected}) async {
    if (widget.onCollapse == null) HapticFeedback.mediumImpact();
    final indexes = {
      for (final file in _files)
        if (file.fileIndex >= 0 && (file.prioritize ?? 4) > 0) file.fileIndex,
    };
    if (selected) {
      indexes.add(index);
    } else {
      indexes.remove(index);
    }

    // Wrapper 将空索引列表解释为下载全部文件。
    if (indexes.isEmpty) {
      await _showError('至少保留一个下载文件。');
      return;
    }

    final result = DownloadWrapperBinding.setFilePriority(key, indexes.toList()..sort());
    if (result.code == DwReason.none) {
      setState(_loadDetail);
    } else {
      await _showError(result.message.isEmpty ? '无法更新下载文件' : result.message);
    }
  }

  Widget _fileContent(TaskStatus status) => ValueListenableBuilder(
    valueListenable: _fileState,
    builder: (_, data, _) => switch (data.error) {
      final String error => Center(
        child: CupertinoButton(
          onPressed: () {
            if (widget.onCollapse == null) HapticFeedback.mediumImpact();
            setState(_loadDetail);
          },
          minimumSize: widget.onCollapse == null ? null : Size.zero,
          child: widget.onCollapse == null
              ? Text('$error，点按重试')
              : const Text('读取失败，点击重试', style: TextStyle(fontSize: 13)),
        ),
      ),
      null when data.files.isEmpty => const Center(child: Text('暂无文件')),
      null when widget.onCollapse != null => DesktopTaskFiles(
        files: data.files,
        onPlay: status == TaskStatus.deleting ? null : _playFile,
        fileAction: status == TaskStatus.deleting ? null : _fileAction,
      ),
      null => TorrentFilePage(
        files: data.files,
        fileTrailingBuilder: status == TaskStatus.deleting ? null : _fileAction,
        onFileTap: status == TaskStatus.deleting
            ? null
            : (file) {
                if (LocalImageViewer.supportsFile(file)) {
                  HapticFeedback.mediumImpact();
                  _viewImage(file);
                } else if (LocalVideoPlayer.supportsFile(file)) {
                  HapticFeedback.mediumImpact();
                  unawaited(_playFile(file));
                }
              },
      ),
    },
  );

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final status = _currentStatus(task);
    if (widget.onCollapse != null) return _desktopInspector(status);
    final paused = status == TaskStatus.paused;
    final safeArea = MediaQuery.paddingOf(context);
    final appBar = GlassAppBar(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      title: const Text('任务详情'),
      leading: GlassIconButton(
        icon: const Icon(CupertinoIcons.back),
        semanticLabel: '返回',
        onPressed: () => Navigator.maybePop(context),
      ),
    );
    final header = Padding(
      padding: EdgeInsets.fromLTRB(20, safeArea.top + appBar.preferredSize.height + 20, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _liveCard(_summary, padding: 16),
          if (status != TaskStatus.deleting) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_firstVideo != null)
                  _control(
                    CupertinoIcons.video_camera,
                    '播放',
                    _busy
                        ? null
                        : () {
                            final video = _firstVideo;
                            if (video != null) unawaited(_playFile(video));
                          },
                  ),
                if (task.key != null &&
                    task.key?.keyType != kKeyTypeLocal &&
                    (status == TaskStatus.downloading || paused))
                  _control(
                    paused ? CupertinoIcons.play : CupertinoIcons.pause,
                    paused ? '继续' : '暂停',
                    _busy ? null : _toggleDownload,
                  ),
                _control(CupertinoIcons.trash, '删除', _busy ? null : _deleteTask, destructive: true),
              ],
            ),
          ],
          const SizedBox(height: 16),
          GlassSegmentedControl(
            height: 40,
            borderRadius: 8,
            indicatorBorderRadius: 6,
            selectedTextStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            unselectedTextStyle: const TextStyle(fontSize: 16),
            segments: const [
              GlassSegment(label: '详情'),
              GlassSegment(label: '文件'),
            ],
            selectedIndex: _selectedTab,
            onSegmentSelected: _selectTab,
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
    return GlassScaffold(
      statusBarStyle: GlassStatusBarStyle.auto,
      appBar: appBar,
      body: SafeArea(
        top: false,
        child: _showFiles
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  Expanded(child: _fileContent(status)),
                ],
              )
            : CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(child: header),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    sliver: SliverList.list(
                      children: [
                        ListenableBuilder(listenable: task, builder: (context, _) => _properties(context)),
                        const SizedBox(height: 12),
                        _liveCard(_speedChart),
                        if (task.key?.keyType == kKeyTypeHttp)
                          ListenableBuilder(
                            listenable: task,
                            builder: (_, _) {
                              final parts = _detail?.httpParts;
                              if (parts == null || parts.length < 2) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: HttpPartsCard(parts: parts),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _desktopInspector(TaskStatus status) {
    return DesktopTaskInspector(
      task: widget.task,
      readDetail: () => _detail,
      status: status,
      fileCount: _files.length,
      files: _showFiles ? _fileContent(status) : null,
      tab: _selectedTab,
      onTab: _selectTab,
      onCopy: _copyValue,
      onClose: widget.onCollapse!,
    );
  }

  // 玻璃外框保持不变，任务回调只更新卡片内容。
  Widget _liveCard(WidgetBuilder content, {double padding = 14}) => GlassContainer(
    shape: const LiquidRoundedRectangle(borderRadius: 14),
    padding: EdgeInsets.all(padding),
    child: RepaintBoundary(
      child: ListenableBuilder(listenable: widget.task, builder: (context, _) => content(context)),
    ),
  );

  Widget _summary(BuildContext context) {
    final colors = AppColors(context);
    final task = widget.task;
    final detail = _detail;
    final status = _currentStatus(task);
    final completed = status == TaskStatus.completed;
    final name = detail?.name ?? task.name;
    final isDirectory = detail?.isDirectory ?? task.isDirectory;
    final iconKind = isDirectory ? 'folder' : FileIcon.kindForExtension(detail?.extension ?? task.extension);
    final totalSize = detail?.totalSize ?? task.totalSize;
    final totalDone = detail?.totalDone ?? task.totalDone;
    final downloadRate = detail?.downloadRate ?? task.downloadRate;
    final progress = completed ? 1.0 : FormatUtil.taskFraction(detail?.progress ?? task.progress);
    final progressPercent = progress == null ? FormatUtil.unknownText : FormatUtil.taskProgress(progress);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CupertinoListTile(
          padding: EdgeInsets.zero,
          leadingSize: 44,
          leadingToTitle: 8,
          leading: Center(child: FileIcon.build(iconKind, colors, size: 42)),
          title: Builder(
            builder: (context) => DefaultTextStyle(
              style: DefaultTextStyle.of(context).style,
              child: Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Semantics(
          label: '下载进度 $progressPercent',
          excludeSemantics: true,
          child: CupertinoLinearActivityIndicator(
            height: 4,
            progress: progress ?? 0,
            color: colors.progressColor(status),
          ),
        ),
        const SizedBox(height: 8),
        TaskStatusRow(
          status: status,
          size: completed
              ? FormatUtil.size(totalSize)
              : '${FormatUtil.size(totalDone)} / ${FormatUtil.size(totalSize)}',
          downloadRate: status == TaskStatus.downloading ? downloadRate : null,
          percent: progressPercent,
        ),
      ],
    );
  }

  Widget _speedChart(BuildContext context) {
    final isBt = widget.task.key?.keyType == kKeyTypeBt;
    return DownloadSpeedChart(
      samples: _detail?.downloadRateHistory ?? const [],
      uploadSamples: isBt ? _detail?.uploadRateHistory ?? const [] : const [],
      completed: _currentStatus(widget.task) == TaskStatus.completed,
    );
  }

  Widget _properties(BuildContext context) {
    final task = widget.task;
    final detail = _detail;
    final status = _currentStatus(task);
    final name = detail?.name ?? task.name;
    final link = task.downloadLink(detail);
    final path = detail?.savePath ?? task.savePath;
    final totalSize = detail?.totalSize ?? task.totalSize;
    final totalDone = detail?.totalDone ?? task.totalDone;
    final completed = status == TaskStatus.completed;
    final isBt = task.key?.keyType == kKeyTypeBt;
    final downloading = status == TaskStatus.downloading;
    final int downloadRate = downloading
        ? (detail?.downloadRate ?? task.downloadRate)
        : (detail?.maxDownloadRate ?? -1);
    final int uploadRate = downloading ? (detail?.uploadRate ?? task.uploadRate) : (detail?.maxUploadRate ?? -1);
    final int completedAtMs = detail?.completedAtMs ?? 0;
    return Column(
      children: [
        _row(context, '名称', name, copyable: true),
        _row(context, '保存路径', path, copyable: true),
        if (link != null) _row(context, '下载链接', link, copyable: true),
        _row(context, '任务大小', FormatUtil.size(totalSize)),
        if (!completed) _row(context, '已下载', FormatUtil.size(totalDone)),
        _row(context, downloading ? '下载速度' : '最大下载速度', FormatUtil.speed(downloadRate)),
        if (isBt) _row(context, downloading ? '上传速度' : '最大上传速度', FormatUtil.speed(uploadRate)),
        if (downloading)
          _row(
            context,
            '剩余时间',
            totalSize < 0 || totalDone < 0
                ? '--'
                : FormatUtil.eta(remainingBytes: totalSize - totalDone, bytesPerSec: downloadRate),
          ),
        if (completed && completedAtMs > 0)
          _row(context, '完成时间', DateTime.fromMillisecondsSinceEpoch(completedAtMs).toString().split('.').first),
        _row(context, '任务状态', status.description),
      ],
    );
  }
}
