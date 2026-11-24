import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, HapticFeedback;
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'components/chart/download_speed_chart.dart';
import 'components/delete_tasks_dialog.dart';
import 'utils/app_colors.dart';
import 'components/local_video_player.dart';
import 'components/task_status_row.dart';
import 'torrent_file_page.dart';
import 'download_task.dart';
import 'engine/download_task_handler.dart';
import 'engine/download_wrapper_binding.dart';
import 'task_status.dart';
import 'utils/file_icon.dart';
import 'utils/format_util.dart';

class DownloadDetailPage extends StatefulWidget {
  const DownloadDetailPage({super.key, required this.task, this.onDeleted});
  final DownloadTask task;
  final VoidCallback? onDeleted;

  @override
  State<DownloadDetailPage> createState() => _DownloadDetailPageState();
}

class _DownloadDetailPageState extends State<DownloadDetailPage> {
  static const int _sampleCapacity = 60;
  TaskSnapshot? _detail;
  int _selectedTab = 0;
  bool _busy = false;
  int? _loadedModifiedAtMs;
  List<TaskFile> _files = const [];
  String? _detailError;
  OverlayEntry? _copyToast;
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
    _loadedModifiedAtMs = null;
    _detail = null;
    _files = const [];
    _detailError = null;
    _loadDetail();
  }

  void _onTaskChanged() {
    if (_loadedModifiedAtMs == widget.task.modifiedAtMs) return;
    setState(_loadDetail);
  }

  void _loadDetail() {
    final TaskKey? key = widget.task.key;
    if (key == null || key.keyType == kKeyTypeLocal) return;

    // 记录触发查询的列表版本。查询可能比下一条回调更早读到内存变化。
    _loadedModifiedAtMs = widget.task.modifiedAtMs;
    final DwResult<Map<String, dynamic>> result = DownloadWrapperBinding.getTask(key.naturalKey);
    final Map<String, dynamic>? data = result.data;
    if (data == null) {
      _detailError = result.message.isEmpty ? '获取任务详情失败' : result.message;
      return;
    }
    _detailError = null;
    final TaskSnapshot detail = TaskSnapshot.fromJson(data);
    _detail = detail;
    _files = (data['files'] as List? ?? const [])
        .map((file) => TaskFile.fromJson(file as Map<String, dynamic>))
        .toList(growable: false);
  }

  @override
  void dispose() {
    widget.task.removeListener(_onTaskChanged);
    _copyToastTimer?.cancel();
    _copyToast?.remove();
    super.dispose();
  }

  TaskStatus _currentStatus(DownloadTask task) {
    final TaskSnapshot? detail = _detail;
    return detail != null && detail.modifiedAtMs > task.modifiedAtMs ? detail.status : task.taskStatus;
  }

  Future<void> _toggleDownload() async {
    setState(() => _busy = true);
    try {
      final task = widget.task;
      final bool paused = _currentStatus(task) == TaskStatus.paused;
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

  Future<void> _showError(String message) => showCupertinoDialog<void>(
    context: context,
    builder: (context) => CupertinoAlertDialog(
      title: const Text('操作失败'),
      content: Text(message),
      actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('好'))],
    ),
  );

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
    final color = action == null ? colors.disabled : enabledColor;
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      minimumSize: const Size(44, 44),
      onPressed: action == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              action();
            },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 6),
          Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: color)),
        ],
      ),
    );
  }

  Widget _legend(Color color, String label, int? rate) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 16, height: 3, color: CupertinoDynamicColor.resolve(color, context)),
      const SizedBox(width: 6),
      Text(
        rate == null ? label : '$label ${FormatUtil.speed(rate)}',
        style: const TextStyle(fontSize: 12, fontFeatures: [FontFeature.tabularFigures()]),
      ),
    ],
  );

  Future<void> _copyValue(String value) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (!mounted) return;
      _copyToastTimer?.cancel();
      _copyToast?.remove();
      _copyToast = OverlayEntry(
        builder: (context) => Positioned(
          left: 24,
          right: 24,
          bottom: MediaQuery.paddingOf(context).bottom + 40,
          child: IgnorePointer(
            child: Center(
              child: Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColors(context).surface,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [BoxShadow(color: CupertinoColors.black.withValues(alpha: 0.12), blurRadius: 16)],
                  ),
                  child: Text(
                    '已复制',
                    style: TextStyle(
                      fontSize: 15,
                      color: AppColors(context).label,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      Overlay.of(context).insert(_copyToast!);
      _copyToastTimer = Timer(const Duration(seconds: 2), () {
        _copyToast?.remove();
        _copyToast = null;
      });
    } catch (error) {
      if (mounted) await _showError('复制失败：$error');
    }
  }

  Widget _row(BuildContext context, String label, String value, {bool copyable = false}) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 30),
    child: Row(
      children: [
        SizedBox(
          width: MediaQuery.textScalerOf(context).scale(64),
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

  Future<void> _playFile(TaskFile file) async {
    final String? error = await LocalVideoPlayer.open(context, file, taskKey: widget.task.key);
    if (!mounted) return;
    if (error == null) {
      setState(_loadDetail);
    } else {
      await _showError(error);
    }
  }

  Widget? _fileAction(TaskFile file) {
    final TaskKey? key = widget.task.key;
    final int? done = file.totalDone;
    if (key == null ||
        key.keyType != kKeyTypeBt ||
        !DownloadWrapperBinding.supportsFilePriority ||
        file.fileIndex < 0 ||
        file.prioritize != 0 ||
        done == null ||
        done >= file.totalSize) {
      return null;
    }
    return CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: _busy
          ? null
          : () async {
              HapticFeedback.mediumImpact();
              final OperationResult result = DownloadWrapperBinding.setFilePriority(key, file.fileIndex, 4);
              if (result.code != DwReason.none && mounted) {
                await _showError(result.message.isEmpty ? '无法加入下载' : result.message);
              }
            },
      child: const Icon(CupertinoIcons.arrow_down_circle, semanticLabel: '加入下载'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    final Color themeColor = colors.action;
    final DownloadTask task = widget.task;
    final TaskSnapshot? detail = _detail;
    final String name = detail?.name ?? task.name;
    final String magnetLink = detail?.magnetLink ?? '';
    final String path = detail?.savePath ?? task.savePath;
    final bool isDirectory = detail?.isDirectory ?? task.isDirectory;
    final String iconKind = isDirectory ? 'folder' : FileIcon.kindForExtension(detail?.extension ?? task.extension);
    final int totalSize = detail?.totalSize ?? task.totalSize;
    final int totalDone = detail?.totalDone ?? task.totalDone;
    final TaskStatus status = _currentStatus(task);
    final bool completed = status == TaskStatus.completed;
    final int downloadRate = status == TaskStatus.downloading ? (detail?.downloadRate ?? task.downloadRate) : -1;
    final int uploadRate = status == TaskStatus.downloading ? (detail?.uploadRate ?? task.uploadRate) : -1;
    final bool paused = status == TaskStatus.paused;
    final firstMp4 = _files.where((file) => !file.isDirectory && file.name.toLowerCase().endsWith('.mp4')).firstOrNull;
    final double progress = detail?.progress ?? task.progress;
    final String progressPercent = progress.isFinite && progress >= 0
        ? '${(progress.clamp(0.0, 1.0) * 100).toStringAsFixed(1)}%'
        : '--';
    return CupertinoPageScaffold(
      backgroundColor: AppColors(context).panel,
      navigationBar: const CupertinoNavigationBar(middle: Text('任务详情')),
      child: SafeArea(
        child: ListenableBuilder(
          listenable: task,
          builder: (context, _) => CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                sliver: SliverList.list(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 52,
                          height: 52,
                          child: Center(
                            child: FaIcon(
                              FileIcon.fontAwesome(iconKind),
                              size: 42,
                              color: colors.fileIconColor(iconKind),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [Text(name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))],
                          ),
                        ),
                      ],
                    ),
                    if (!completed) ...[
                      const SizedBox(height: 24),
                      Semantics(
                        label: '下载进度 $progressPercent',
                        child: CupertinoLinearActivityIndicator(
                          color: themeColor,
                          progress: progress.isFinite ? progress.clamp(0.0, 1.0) : 0,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TaskStatusRow(
                        status: status,
                        size: '${FormatUtil.size(totalDone)} / ${FormatUtil.size(totalSize)}',
                        downloadRate: status == TaskStatus.downloading ? downloadRate : null,
                        percent: progressPercent,
                      ),
                    ],
                    const SizedBox(height: 24),
                    Container(
                      decoration: BoxDecoration(
                        color: AppColors(context).surface,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.spaceEvenly,
                        children: [
                          _control(
                            CupertinoIcons.play,
                            '播放',
                            _busy || firstMp4 == null
                                ? null
                                : () {
                                    if (_selectedTab != 1) setState(() => _selectedTab = 1);
                                    unawaited(_playFile(firstMp4));
                                  },
                          ),
                          if (task.key != null &&
                              task.key?.keyType != kKeyTypeLocal &&
                              (status == TaskStatus.downloading || paused))
                            _control(
                              paused ? CupertinoIcons.play_circle : CupertinoIcons.pause_circle,
                              paused ? '继续' : '暂停',
                              _busy ? null : _toggleDownload,
                            ),
                          _control(CupertinoIcons.trash, '删除', _busy ? null : _deleteTask, destructive: true),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        for (final (index, title) in ['详情', '文件'].indexed)
                          Semantics(
                            selected: _selectedTab == index,
                            child: CupertinoButton(
                              minimumSize: const Size(64, 44),
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              onPressed: () {
                                if (_selectedTab == index) return;
                                HapticFeedback.selectionClick();
                                setState(() => _selectedTab = index);
                              },
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    title,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: _selectedTab == index ? FontWeight.w600 : FontWeight.w500,
                                      color: _selectedTab == index ? themeColor : AppColors(context).secondary,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Container(
                                    height: 2,
                                    width: 32,
                                    color: _selectedTab == index ? themeColor : CupertinoColors.transparent,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    Container(height: 0.5, color: AppColors(context).separator),
                    const SizedBox(height: 12),
                    if (_selectedTab == 0) ...[
                      _row(context, '名称', name, copyable: true),
                      _row(context, '保存路径', path, copyable: true),
                      if (magnetLink.startsWith('magnet:')) _row(context, '链接', magnetLink, copyable: true),
                      if (!completed) ...[
                        _row(context, '任务大小', FormatUtil.size(totalSize)),
                        _row(context, '已下载', FormatUtil.size(totalDone)),
                      ],
                      _row(context, '下载速度', FormatUtil.speed(downloadRate)),
                      _row(context, '上传速度', FormatUtil.speed(uploadRate)),
                      _row(
                        context,
                        '剩余时间',
                        totalSize < 0 || totalDone < 0 || status != TaskStatus.downloading
                            ? '--'
                            : FormatUtil.eta(remainingBytes: totalSize - totalDone, bytesPerSec: downloadRate),
                      ),
                      _row(context, '任务状态', status.description),
                      const SizedBox(height: 12),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors(context).surface,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 16,
                                runSpacing: 6,
                                children: [
                                  _legend(colors.downloadData, '下载', status == TaskStatus.downloading ? downloadRate : null),
                                  _legend(
                                    colors.uploadData,
                                    '上传',
                                    status == TaskStatus.downloading ? uploadRate : null,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              DownloadSpeedChart(
                                samples: detail?.downloadRateHistory ?? const [],
                                uploadSamples: detail?.uploadRateHistory ?? const [],
                                capacity: _sampleCapacity,
                                color: colors.downloadData,
                                uploadColor: colors.uploadData,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
              if (_selectedTab == 1)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  sliver: SliverFillRemaining(
                    hasScrollBody: _detailError == null && _files.isNotEmpty,
                    child: switch (_detailError) {
                      final String error => Center(
                        child: CupertinoButton(
                          onPressed: () {
                            HapticFeedback.mediumImpact();
                            setState(_loadDetail);
                          },
                          child: Text('$error，点按重试'),
                        ),
                      ),
                      null when _files.isEmpty => const Center(child: Text('暂无文件')),
                      null => TorrentFilePage(
                        files: _files,
                        fileTrailingBuilder: _fileAction,
                        onFileTap: (file) {
                          if (FileIcon.kindOf(file.name) != 'video') return;
                          HapticFeedback.mediumImpact();
                          unawaited(_playFile(file));
                        },
                      ),
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
