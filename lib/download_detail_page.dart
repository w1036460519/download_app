import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show Clipboard, ClipboardData, HapticFeedback;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'components/bt_task_controls.dart';
import 'components/chart/download_speed_chart.dart';
import 'components/delete_tasks_dialog.dart';
import 'components/http_parts_card.dart';
import 'components/local_image_viewer.dart';
import 'components/local_video_player.dart';
import 'components/mobile_download_confirmation.dart';
import 'components/task_sharing_control.dart';
import 'components/task_status_row.dart';
import 'download_task.dart';
import 'engine/download_task_handler.dart';
import 'engine/download_engine_binding.dart';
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
  const DownloadDetailPage({
    super.key,
    required this.task,
    this.onDeleted,
    this.onCollapse,
    this.openFiles = false,
    this.readTask = DownloadEngineBinding.getTask,
    this.setSharingStopped,
  });
  final Future<DwResult<TaskDetails>> Function(TaskKey) readTask;
  final Future<String?> Function(DownloadTask, bool)? setSharingStopped;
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

  final _detailScroll = ScrollController();
  final _detailState = ValueNotifier<TaskSnapshot?>(null);
  TaskSnapshot? get _detail => _detailState.value;
  late Listenable _live = Listenable.merge([widget.task, _detailState]);
  late TaskStatus _loadedStatus;
  TaskStatus get _actionState => _currentStatus(widget.task);
  int _requestVersion = 0;
  Timer? _detailRetry;
  bool _reading = false;
  bool _pending = false;
  late int _selectedTab = widget.openFiles ? 1 : 0;
  bool _busy = false;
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
    _loadedStatus = _actionState;
    widget.task.addListener(_onTaskChanged);
    unawaited(_loadDetail());
  }

  @override
  void didUpdateWidget(covariant DownloadDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.task, widget.task)) return;
    _detailRetry?.cancel();
    oldWidget.task.removeListener(_onTaskChanged);
    widget.task.addListener(_onTaskChanged);
    _requestVersion++;
    _reading = _pending = false;
    _live = Listenable.merge([widget.task, _detailState]);
    _detailState.value = null;
    _loadedStatus = _actionState;
    _fileState.value = (files: const [], error: null);
    unawaited(_loadDetail());
  }

  bool get _showFiles => _selectedTab == 1;

  void _selectTab(int index) {
    if (_selectedTab == index) return;
    if (widget.onCollapse == null) HapticFeedback.selectionClick();
    setState(() {
      _selectedTab = index;
      if (_showFiles && _fileState.value.error != null && !_reading) unawaited(_loadDetail());
    });
  }

  void _onTaskChanged() {
    if (_loadedStatus != _actionState) {
      setState(() => _loadedStatus = _actionState);
    }
    // 摘要不再携带速率历史、分片和文件，只有当前详情页需要跟随变更查询。
    unawaited(_loadDetail());
  }

  Future<void> _loadDetail({int attempt = 0}) async {
    _detailRetry?.cancel();
    final task = widget.task;
    final key = task.key;
    if (key == null || key.keyType == kKeyTypeLocal || task.taskStatus == TaskStatus.deleting) return;
    if (_reading) {
      _pending = true;
      return;
    }

    _pending = false;
    _reading = true;
    final version = ++_requestVersion;
    try {
      final result = await widget.readTask(key);
      if (!mounted || version != _requestVersion || task.taskStatus == TaskStatus.deleting) return;
      final data = result.data;
      if (data == null) {
        // 暂停后没有进度事件来触发下一次读取，只对连接失败做有限重试。
        if (result.code == 2 && task.isPaused && attempt < 2) {
          _detailRetry = Timer(Duration(milliseconds: 400 << attempt), () {
            if (mounted && version == _requestVersion && task.isPaused) {
              unawaited(_loadDetail(attempt: attempt + 1));
            }
          });
        }
        final message = result.message.isEmpty ? '获取任务详情失败' : result.message;
        if (_fileState.value.error != message) {
          LogManager.instance.w('[任务详情] 查询失败 $key status=${task.taskStatus.name} code=${result.code}');
        }
        _fileState.value = (files: _files, error: message);
        return;
      }
      if (data.snapshot.key != key || data.snapshot.modifiedAtMs < (_detail?.modifiedAtMs ?? 0)) return;
      final before = (_actionState, _files.length, _firstVideo != null);
      task.rememberCurve(data.snapshot);
      _detailState.value = data.snapshot;
      // 文件树、首个可播放文件和播放列表共用同一份选择结果，保留种子原始索引。
      final files = key.keyType == kKeyTypeBt
          ? data.files.where((file) => file.selected == true).toList(growable: false)
          : data.files;
      _fileState.value = (files: files, error: null);
      if (before != (_actionState, files.length, _firstVideo != null)) {
        setState(() => _loadedStatus = _actionState);
      }
    } finally {
      // 旧任务的请求不能结束新任务的读取。慢请求期间多个变更仅补查一次。
      if (mounted && version == _requestVersion) {
        _reading = false;
        if (_pending) {
          _pending = false;
          unawaited(_loadDetail());
        }
      }
    }
  }

  @override
  void dispose() {
    _detailRetry?.cancel();
    widget.task.removeListener(_onTaskChanged);
    _detailScroll.dispose();
    _detailState.dispose();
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
      final bool canResume = _currentStatus(task).canResume;
      if (canResume && (!await confirmMobileDownload(context) || !mounted)) return;
      final String? error = canResume
          ? await DownloadTaskHandler.instance.resumeTask(task)
          : await DownloadTaskHandler.instance.pauseTask(task);
      if (error != null && mounted) await _showError(error);
    } catch (error) {
      if (mounted) await _showError('$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setSharingStopped(bool stopped) async {
    final task = widget.task;
    bool active() => mounted && identical(widget.task, task) && _currentStatus(task) != TaskStatus.deleting;
    if (_busy || !active()) return;
    setState(() => _busy = true);
    try {
      final apply = widget.setSharingStopped ?? DownloadTaskHandler.instance.setSharingStopped;
      final error = await apply(task, stopped);
      if (!active()) return;
      // 成功时由 Rust 变更通知刷新详情，失败时保持最后一次已确认的状态。
      if (error != null) await _showError(error);
    } catch (_) {
      if (active()) await _showError('未能确认分享设置，请刷新任务状态');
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
    final task = widget.task;
    final deleteFiles = await confirmTaskDeletion(context, 1);
    if (deleteFiles == null ||
        !mounted ||
        !identical(task, widget.task) ||
        _currentStatus(task) == TaskStatus.deleting) {
      return;
    }
    setState(() => _busy = true);
    try {
      final String? error = await DownloadTaskHandler.instance.deleteTask(task, deleteFiles: deleteFiles);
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
      quality: GlassQuality.premium,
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
      unawaited(_loadDetail());
    } else {
      await _showError(error);
    }
  }

  Widget _fileContent(TaskStatus status) => ValueListenableBuilder(
    valueListenable: _fileState,
    builder: (_, data, _) => switch (data.error) {
      final String error => Center(
        child: CupertinoButton(
          onPressed: () {
            if (widget.onCollapse == null) HapticFeedback.mediumImpact();
            unawaited(_loadDetail());
          },
          minimumSize: widget.onCollapse == null ? null : Size.zero,
          child: widget.onCollapse == null
              ? Text('$error，点按重试')
              : const Text('读取失败，点击重试', style: TextStyle(fontSize: 13)),
        ),
      ),
      null when data.files.isEmpty => const Center(child: Text('暂无文件')),
      null when widget.onCollapse != null => DesktopTaskFiles(files: data.files),
      null => TorrentFilePage(
        files: data.files,
        onFileTap: kIsWeb || status == TaskStatus.deleting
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
    final canResume = status.canResume;
    final safeArea = MediaQuery.paddingOf(context);
    final appBar = GlassAppBar.pinned(
      // 文件页的任务头固定，下面的文件列表不会滚到导航栏下方。
      scrollController: _showFiles ? null : _detailScroll,
      surfaceStyle: _showFiles ? GlassAppBarSurfaceStyle.transparent : GlassAppBarSurfaceStyle.automatic,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      title: const Text('任务详情'),
    );
    final header = Padding(
      padding: EdgeInsets.fromLTRB(20, safeArea.top + appBar.preferredSize.height + 20, 20, 0),
      child: GlassBackdropGroup.hoisted(
        backdrop: const SizedBox.shrink(),
        overlay: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _liveCard(_summary, padding: 16, quality: GlassQuality.premium),
            if (status != TaskStatus.deleting) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!kIsWeb && _firstVideo != null)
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
                      (status == TaskStatus.downloading || canResume))
                    _control(
                      canResume ? CupertinoIcons.play : CupertinoIcons.pause,
                      canResume ? '继续' : '暂停',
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
                key: const PageStorageKey('task-detail'),
                controller: _detailScroll,
                slivers: [
                  SliverToBoxAdapter(child: header),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    sliver: SliverList.list(
                      children: [
                        ListenableBuilder(listenable: _live, builder: (context, _) => _properties(context)),
                        const SizedBox(height: 12),
                        _liveCard(_speedChart),
                        if (task.key?.keyType == kKeyTypeHttp)
                          ListenableBuilder(
                            listenable: _live,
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
      changes: _live,
      status: status,
      fileCount: _files.length,
      files: _showFiles ? _fileContent(status) : null,
      tab: _selectedTab,
      onTab: _selectTab,
      onCopy: _copyValue,
      onSharingChanged: _busy ? null : _setSharingStopped,
      onClose: widget.onCollapse!,
    );
  }

  // 玻璃外框保持不变，任务摘要和异步详情只更新卡片内容。
  Widget _liveCard(WidgetBuilder content, {double padding = 14, GlassQuality? quality}) => GlassContainer(
    quality: quality,
    shape: const LiquidRoundedRectangle(borderRadius: 14),
    padding: EdgeInsets.all(padding),
    child: RepaintBoundary(
      child: ListenableBuilder(listenable: _live, builder: (context, _) => content(context)),
    ),
  );

  Widget _summary(BuildContext context) {
    final colors = AppColors(context);
    final task = widget.task;
    final detail = (_detail?.modifiedAtMs ?? 0) >= task.modifiedAtMs ? _detail : null;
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
          statusHint: task.statusDescription(status, detail),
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
    final curve = widget.task.speedCurve(_detail);
    return DownloadSpeedChart(
      samples: curve.down,
      uploadSamples: widget.task.canShare ? curve.up : const [],
      completed: _currentStatus(widget.task) == TaskStatus.completed,
    );
  }

  Widget _properties(BuildContext context) {
    final task = widget.task;
    final detail = (_detail?.modifiedAtMs ?? 0) >= task.modifiedAtMs ? _detail : null;
    final status = _currentStatus(task);
    final name = detail?.name ?? task.name;
    final link = task.downloadLink(detail);
    final path = detail?.savePath ?? task.savePath;
    final totalSize = detail?.totalSize ?? task.totalSize;
    final totalDone = detail?.totalDone ?? task.totalDone;
    final completed = status == TaskStatus.completed;
    final downloading = status == TaskStatus.downloading;
    final int downloadRate = downloading
        ? (detail?.downloadRate ?? task.downloadRate)
        : (detail?.maxDownloadRate ?? -1);
    final currentUpload = detail?.uploadRate ?? task.uploadRate;
    final showLiveUpload = downloading || (completed && (currentUpload > 0 || detail?.share == 'Serving'));
    final uploadRate = showLiveUpload ? currentUpload : (detail?.maxUploadRate ?? -1);
    final int completedAtMs = detail?.completedAtMs ?? 0;
    return Column(
      children: [
        _row(context, '名称', name, copyable: true),
        _row(context, '保存路径', path, copyable: true),
        if (link != null) _row(context, '下载链接', link, copyable: true),
        _row(context, '任务大小', FormatUtil.size(totalSize)),
        if (!completed) _row(context, '已写入', FormatUtil.size(totalDone)),
        if (detail != null)
          for (final (label, bytes) in detail.transferMetrics) _row(context, label, FormatUtil.size(bytes)),
        _row(context, downloading ? '下载速度' : '峰值下载速度', FormatUtil.speed(downloadRate)),
        if (detail?.connections case final int count) _row(context, '连接数', count.toString()),
        if (detail != null && status != TaskStatus.deleting) BtTaskControls(detail: detail),
        if (detail?.trackerUpdate case final summary?) _row(context, 'Tracker 更新', summary),
        if (detail?.shareLabel case final label?) ...[
          _row(context, '分享状态', label),
          _row(context, '已上传', FormatUtil.size(detail!.uploadedBytes)),
          TaskSharingControl(
            detail: detail,
            onChanged: _busy || status == TaskStatus.deleting ? null : _setSharingStopped,
          ),
        ],
        if (task.canShare) _row(context, showLiveUpload ? '上传速度' : '最大上传速度', FormatUtil.speed(uploadRate)),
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
        _row(context, '任务状态', task.statusDescription(status, detail) ?? status.description),
        if (status == TaskStatus.error) _row(context, '失败原因', task.failureReason(detail)),
      ],
    );
  }
}
