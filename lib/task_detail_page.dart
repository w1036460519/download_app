import 'package:cupertino_ui/cupertino_ui.dart';

import 'components/animations.dart';
import 'components/hover_effect.dart';
import 'components/task_status_style.dart';
import 'download_task.dart';
import 'engine/download_task_handler.dart';
import 'components/task_file_info.dart';
import 'video_player_page.dart';
import 'task_status.dart';
import 'utils/format_util.dart';
import 'utils/video_util.dart';

/// 任务文件详情页
///
/// 展示 torrent 任务中包含的全部文件，标识已下载/失效/未下载三种状态。
/// 未下载与失效文件可通过重新设置优先级触发下载。
class TaskDetailPage extends StatefulWidget {
  const TaskDetailPage({super.key, required this.task});

  final DownloadTask task;

  @override
  State<TaskDetailPage> createState() => _TaskDetailPageState();
}

class _TaskDetailPageState extends State<TaskDetailPage> {
  List<TaskFileInfo>? _files;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadFiles();
  }

  Future<void> _loadFiles() async {
    final handler = DownloadTaskHandler.instance;
    final files = await handler.getFileListWithFallback(widget.task);
    if (mounted) {
      setState(() {
        _files = files;
        _loading = false;
      });
    }
  }

  /// 进入播放页（边下边播）
  void _openPlayer(TaskFileInfo file) {
    final task = widget.task;
    if (task.taskId == null) return;
    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => VideoPlayerPage(
          taskId: task.taskId!,
          fileIndex: file.index,
          title: file.displayName,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(
      context,
    );
    final task = widget.task;
    final rawProgress = task.progress > 1.0
        ? task.progress / 100.0
        : task.progress;

    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: Text(
          task.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      child: Column(
        children: [
          // 头部任务概要
          FadeSlideIn(delayMs: 0, offset: 8, child: _buildHeader(rawProgress)),
          Container(
            height: 0.5,
            color: CupertinoColors.separator.resolveFrom(context),
          ),
          // 文件列表
          Expanded(
            child: _loading
                ? const Center(child: CupertinoActivityIndicator())
                : _files == null || _files!.isEmpty
                ? Center(
                    child: Text(
                      '暂无文件信息',
                      style: TextStyle(color: secondaryLabelColor),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: _files!.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 2),
                    itemBuilder: (_, i) => FadeSlideIn(
                      delayMs: (i * 30).clamp(0, 300),
                      offset: 6,
                      child: _buildFileItem(_files![i]),
                    ),
                  ),
          ),
          // 底部统计栏
          if (_files != null && _files!.isNotEmpty)
            FadeSlideIn(delayMs: 200, offset: 8, child: _buildBottomBar()),
        ],
      ),
    );
  }

  /// 头部任务概要区域
  Widget _buildHeader(double rawProgress) {
    final task = widget.task;
    final primaryColor = CupertinoTheme.of(context).primaryColor;
    final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(
      context,
    );
    return Container(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            task.displayName,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildChip(
                icon: _statusIcon(task.taskStatus),
                label: task.taskStatus.description,
                color: TaskStatusStyle.of(task.taskStatus, context),
              ),
              const SizedBox(width: 8),
              Text(
                FormatUtil.size(task.totalSize),
                style: TextStyle(fontSize: 13, color: secondaryLabelColor),
              ),
              const Spacer(),
              Text(
                task.progressPercent,
                style: TextStyle(
                  fontSize: 13,
                  color: primaryColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          if (rawProgress >= 0 && task.taskStatus != TaskStatus.completed) ...[
            const SizedBox(height: 8),
            AnimatedProgress(
              value: rawProgress,
              backgroundColor: CupertinoColors.systemGrey4.resolveFrom(context),
              valueColor: primaryColor,
            ),
          ],
        ],
      ),
    );
  }

  /// 单个文件条目
  Widget _buildFileItem(TaskFileInfo file) {
    final displayName = file.displayName;
    final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(
      context,
    );
    final primaryColor = CupertinoTheme.of(context).primaryColor;

    final statusColor = TaskStatusStyle.ofFile(file.status, context);
    final statusIcon = switch (file.status) {
      FileStatus.downloaded => CupertinoIcons.check_mark_circled,
      FileStatus.invalid => CupertinoIcons.exclamationmark_triangle,
      FileStatus.notDownloaded => CupertinoIcons.cloud_download,
    };
    final showPlayBtn = VideoUtil.isVideo(file.name);

    return HoverEffect(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(CupertinoIcons.doc, size: 20, color: secondaryLabelColor),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayName,
                    style: const TextStyle(fontSize: 14),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    FormatUtil.size(file.size),
                    style: TextStyle(fontSize: 12, color: secondaryLabelColor),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // 状态标签
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(statusIcon, size: 16, color: statusColor),
                const SizedBox(width: 4),
                Text(
                  file.status.label,
                  style: TextStyle(fontSize: 12, color: statusColor),
                ),
              ],
            ),
            if (showPlayBtn) ...[
              const SizedBox(width: 8),
              SpringScale(
                onTap: () => _openPlayer(file),
                child: Icon(
                  CupertinoIcons.play_circle,
                  size: 20,
                  color: primaryColor,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 底部统计栏
  Widget _buildBottomBar() {
    final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(
      context,
    );
    final systemGrey5Color = CupertinoColors.systemGrey5.resolveFrom(context);
    final separatorColor = CupertinoColors.separator.resolveFrom(context);
    final files = _files!;
    final totalFiles = files.length;
    final downloadedFiles = files
        .where((f) => f.status == FileStatus.downloaded)
        .length;
    final totalSize = files.fold<int>(0, (sum, f) => sum + f.size);
    final downloadedSize = files
        .where((f) => f.status == FileStatus.downloaded)
        .fold<int>(0, (sum, f) => sum + f.size);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: systemGrey5Color,
        border: Border(top: BorderSide(color: separatorColor, width: 0.5)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            '已下载 $downloadedFiles / $totalFiles 个文件',
            style: TextStyle(fontSize: 13, color: secondaryLabelColor),
          ),
          Text(
            '${FormatUtil.size(downloadedSize)} / ${FormatUtil.size(totalSize)}',
            style: TextStyle(fontSize: 13, color: secondaryLabelColor),
          ),
        ],
      ),
    );
  }

  /// 标签组件
  Widget _buildChip({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 12, color: color)),
        ],
      ),
    );
  }

  // ========== 辅助方法 ==========

  static IconData _statusIcon(TaskStatus status) => switch (status) {
    TaskStatus.downloading => CupertinoIcons.cloud_download,
    TaskStatus.paused => CupertinoIcons.pause,
    TaskStatus.completed => CupertinoIcons.check_mark_circled,
    TaskStatus.error => CupertinoIcons.exclamationmark_circle,
    TaskStatus.fail => CupertinoIcons.exclamationmark_circle,
    TaskStatus.queued => CupertinoIcons.clock,
    TaskStatus.resolving => CupertinoIcons.search,
    TaskStatus.parsed => CupertinoIcons.check_mark,
    TaskStatus.invalidated => CupertinoIcons.xmark_circle,
    TaskStatus.deleting => CupertinoIcons.trash,
  };
}
