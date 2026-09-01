import 'package:material_ui/material_ui.dart';

import 'components/animations.dart';
import 'components/hover_effect.dart';
import 'components/task_status_style.dart';
import 'download_task.dart';
import 'engine/magnet/magnet_task_handler.dart';
import 'engine/magnet/task_file_info.dart';
import 'video_player_page.dart';
import 'task_status.dart';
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
    final handler = MagnetTaskHandler.instance;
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
    final displayName = file.name.contains('/')
        ? file.name.substring(file.name.lastIndexOf('/') + 1)
        : file.name;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VideoPlayerPage(
          taskId: task.taskId!,
          fileIndex: file.index,
          title: displayName,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final task = widget.task;
    final rawProgress = task.progress > 1.0
        ? task.progress / 100.0
        : task.progress;

    return Scaffold(
      appBar: AppBar(
        title: Text(task.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Column(
        children: [
          // 头部任务概要
          FadeSlideIn(
            delayMs: 0,
            offset: 8,
            child: _buildHeader(colorScheme, rawProgress),
          ),
          const Divider(height: 1),
          // 文件列表
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _files == null || _files!.isEmpty
                ? Center(
                    child: Text(
                      '暂无文件信息',
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: _files!.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 2),
                    itemBuilder: (_, i) => FadeSlideIn(
                      delayMs: (i * 30).clamp(0, 300),
                      offset: 6,
                      child: _buildFileItem(_files![i], colorScheme),
                    ),
                  ),
          ),
          // 底部统计栏
          if (_files != null && _files!.isNotEmpty)
            FadeSlideIn(
              delayMs: 200,
              offset: 8,
              child: _buildBottomBar(colorScheme),
            ),
        ],
      ),
    );
  }

  /// 头部任务概要区域
  Widget _buildHeader(ColorScheme colorScheme, double rawProgress) {
    final task = widget.task;
    return Container(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            task.name,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildChip(
                colorScheme,
                icon: _statusIcon(task.taskStatus),
                label: task.taskStatus.description,
                color: TaskStatusStyle.of(task.taskStatus, colorScheme),
              ),
              const SizedBox(width: 8),
              Text(
                _formatSize(task.totalSize),
                style: TextStyle(
                  fontSize: 13,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              Text(
                task.progressPercent,
                style: TextStyle(
                  fontSize: 13,
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          if (rawProgress >= 0 && task.taskStatus != TaskStatus.completed) ...[
            const SizedBox(height: 8),
            AnimatedProgress(
              value: rawProgress,
              backgroundColor: colorScheme.surfaceContainerHighest,
              valueColor: colorScheme.primary,
            ),
          ],
        ],
      ),
    );
  }

  /// 单个文件条目
  Widget _buildFileItem(TaskFileInfo file, ColorScheme colorScheme) {
    // 取最后一级路径名展示
    final displayName = file.name.contains('/')
        ? file.name.substring(file.name.lastIndexOf('/') + 1)
        : file.name;

    final statusColor = TaskStatusStyle.ofFile(file.status, colorScheme);
    final statusIcon = switch (file.status) {
      FileStatus.downloaded => Icons.check_circle,
      FileStatus.invalid => Icons.warning,
      FileStatus.notDownloaded => Icons.cloud_download,
    };
    final showPlayBtn = VideoUtil.isVideo(file.name);

    return HoverEffect(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(
              Icons.insert_drive_file_outlined,
              size: 20,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Tooltip(
                message: file.name,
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
                      _formatSize(file.size),
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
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
                  Icons.play_circle_outline,
                  size: 20,
                  color: colorScheme.primary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 底部统计栏
  Widget _buildBottomBar(ColorScheme colorScheme) {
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
        color: colorScheme.surfaceContainerHighest,
        border: Border(
          top: BorderSide(color: colorScheme.outlineVariant, width: 0.5),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            '已下载 $downloadedFiles / $totalFiles 个文件',
            style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant),
          ),
          Text(
            '${_formatSize(downloadedSize)} / ${_formatSize(totalSize)}',
            style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  /// 标签组件
  Widget _buildChip(
    ColorScheme colorScheme, {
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
    TaskStatus.downloading => Icons.download,
    TaskStatus.paused => Icons.pause,
    TaskStatus.completed => Icons.check_circle,
    TaskStatus.error => Icons.error,
    TaskStatus.queued => Icons.schedule,
    TaskStatus.resolving => Icons.travel_explore,
    TaskStatus.invalidated => Icons.block,
  };

  static String _formatSize(int bytes) {
    if (bytes < 0) return '未知';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}
