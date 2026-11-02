import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import 'components/chart/download_speed_chart.dart';
import 'download_task.dart';
import 'engine/download_task_handler.dart';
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
  final List<double> _samples = [];
  final List<double> _uploadSamples = [];
  double _mockUploadRate = 160 * 1024;
  double _maxDownloadRate = 0;
  double _maxUploadRate = 0;
  final math.Random _random = math.Random();
  double _mockDownloadRate = 1.8 * 1024 * 1024;
  Timer? _timer;
  int _selectedTab = 0;
  bool _busy = false;
  OverlayEntry? _copyToast;
  Timer? _copyToastTimer;

  @override
  void initState() {
    super.initState();
    for (var i = 0; i < 60; i++) {
      _sample();
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(_sample));
  }

  void _sample() {
    // 有界随机游走，让相邻采样点连续变化；不修改任务的真实速率。
    _mockDownloadRate = (_mockDownloadRate + (_random.nextDouble() - 0.5) * 400 * 1024)
        .clamp(300 * 1024, 4 * 1024 * 1024)
        .toDouble();
    _mockUploadRate = (_mockUploadRate + (_random.nextDouble() - 0.5) * 60 * 1024).clamp(0, 500 * 1024).toDouble();
    _maxDownloadRate = math.max(_maxDownloadRate, _mockDownloadRate);
    _maxUploadRate = math.max(_maxUploadRate, _mockUploadRate);
    _samples.add(_mockDownloadRate);
    _uploadSamples.add(_mockUploadRate);
    if (_uploadSamples.length > 60) _uploadSamples.removeAt(0);
    if (_samples.length > 60) _samples.removeAt(0);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _copyToastTimer?.cancel();
    _copyToast?.remove();
    super.dispose();
  }

  Future<void> _toggleDownload() async {
    setState(() => _busy = true);
    try {
      final task = widget.task;
      String? error;
      if (task.key == null) {
        task.taskStatus = task.isPaused ? TaskStatus.downloading : TaskStatus.paused;
      } else {
        error = task.isPaused
            ? await DownloadTaskHandler.instance.resumeTask(task)
            : await DownloadTaskHandler.instance.pauseTask(task);
      }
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
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('删除任务？'),
        content: const Text('仅删除下载任务，保留已下载的文件。'),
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
    setState(() => _busy = true);
    try {
      if (widget.task.key != null) await DownloadTaskHandler.instance.deleteTask(widget.task);
      if (!mounted) return;
      widget.onDeleted?.call();
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) await _showError('$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _control(IconData icon, String title, VoidCallback? action, {bool destructive = false}) => CupertinoButton(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    minimumSize: const Size(44, 44),
    onPressed: action,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 20,
          color: action == null
              ? CupertinoColors.tertiaryLabel.resolveFrom(context)
              : destructive
              ? CupertinoColors.systemRed.resolveFrom(context)
              : null,
        ),
        const SizedBox(width: 6),
        Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: action == null
                ? CupertinoColors.tertiaryLabel.resolveFrom(context)
                : destructive
                ? CupertinoColors.systemRed.resolveFrom(context)
                : null,
          ),
        ),
      ],
    ),
  );

  Widget _legend(Color color, String label, double rate) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 16, height: 3, color: CupertinoDynamicColor.resolve(color, context)),
      const SizedBox(width: 6),
      Text('$label ${FormatUtil.speed(rate.round())}', style: const TextStyle(fontSize: 13)),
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
                    color: CupertinoColors.secondarySystemBackground.resolveFrom(context),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [BoxShadow(color: CupertinoColors.black.withValues(alpha: 0.12), blurRadius: 16)],
                  ),
                  child: Text(
                    '已复制',
                    style: TextStyle(
                      fontSize: 15,
                      color: CupertinoColors.label.resolveFrom(context),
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
    constraints: const BoxConstraints(minHeight: 36),
    child: Row(
      children: [
        SizedBox(
          width: MediaQuery.textScalerOf(context).scale(120),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: CupertinoColors.secondaryLabel.resolveFrom(context)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis)),
        if (copyable)
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 36),
            foregroundColor: CupertinoColors.secondaryLabel.resolveFrom(context),
            onPressed: () => _copyValue(value),
            child: Icon(CupertinoIcons.doc_on_doc, size: 18, semanticLabel: '复制$label'),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    return CupertinoPageScaffold(
      backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
      navigationBar: const CupertinoNavigationBar(middle: Text('任务详情')),
      child: SafeArea(
        child: ListenableBuilder(
          listenable: task,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FileIcon.of(task.fullPath, size: 52),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [Text(task.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Semantics(
                label: '下载进度 ${task.progressPercent}',
                child: CupertinoLinearActivityIndicator(
                  progress: task.progress.isFinite ? task.progress.clamp(0.0, 1.0) : 0,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${FormatUtil.size(task.totalDone)} / ${FormatUtil.size(task.totalSize)} · ${task.progressPercent}',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 24),
              Container(
                decoration: BoxDecoration(
                  color: CupertinoColors.secondarySystemBackground.resolveFrom(context),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceEvenly,
                  children: [
                    _control(CupertinoIcons.play, '播放', null),
                    if (task.isDownloading || task.isPaused)
                      _control(
                        task.isPaused ? CupertinoIcons.arrow_down_circle : CupertinoIcons.pause,
                        task.isPaused ? '继续' : '暂停',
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
                        onPressed: () => setState(() => _selectedTab = index),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: _selectedTab == index ? FontWeight.w600 : FontWeight.w400,
                                color: _selectedTab == index
                                    ? CupertinoTheme.of(context).primaryColor
                                    : CupertinoColors.secondaryLabel.resolveFrom(context),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              height: 2,
                              width: 32,
                              color: _selectedTab == index
                                  ? CupertinoTheme.of(context).primaryColor
                                  : CupertinoColors.transparent,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              Container(height: 0.5, color: CupertinoColors.separator.resolveFrom(context)),
              const SizedBox(height: 12),
              if (_selectedTab == 0) ...[
                _row(context, '名称', task.name, copyable: true),
                _row(context, '保存路径', task.fullPath, copyable: true),
                _row(context, '任务大小', FormatUtil.size(task.totalSize)),
                _row(context, '已下载', FormatUtil.size(task.totalDone)),
                _row(context, '最大下载速度', FormatUtil.speed(_maxDownloadRate.round())),
                _row(context, '最大上传速度', FormatUtil.speed(_maxUploadRate.round())),
                _row(
                  context,
                  '剩余时间',
                  task.totalSize < 0 || task.totalDone < 0 || !task.isDownloading
                      ? '--'
                      : FormatUtil.eta(remainingBytes: task.totalSize - task.totalDone, bytesPerSec: task.downloadRate),
                ),
                _row(context, '任务状态', task.taskStatus.description),
                const SizedBox(height: 12),
                DownloadSpeedChart(samples: _samples, uploadSamples: _uploadSamples, color: CupertinoColors.systemBlue),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 24,
                  runSpacing: 8,
                  children: [
                    _legend(CupertinoColors.systemBlue, '下载', _mockDownloadRate),
                    _legend(CupertinoColors.systemGreen, '上传', _mockUploadRate),
                  ],
                ),
                const SizedBox(height: 8),
              ] else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Center(
                    child: Text(
                      '文件列表待接入',
                      style: TextStyle(fontSize: 15, color: CupertinoColors.secondaryLabel.resolveFrom(context)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
