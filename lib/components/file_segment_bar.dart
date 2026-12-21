import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show listEquals;

import '../engine/models/task_file.dart';
import '../utils/app_colors.dart';

/// 普通文件使用线性进度，分段下载保留实际字节位置和失败区间。
class FileSegmentBar extends StatelessWidget {
  const FileSegmentBar({super.key, required this.file});

  final TaskFile file;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    final color = file.totalSize > 0 && (file.totalDone ?? 0) >= file.totalSize ? colors.success : colors.action;
    if (file.segments.isEmpty || file.totalSize <= 0) {
      return CupertinoLinearActivityIndicator(
        progress: file.totalSize > 0 ? ((file.totalDone ?? 0) / file.totalSize).clamp(0.0, 1.0) : 0,
        height: 4,
        color: color,
      );
    }
    return SizedBox(
      height: 4,
      width: double.infinity,
      child: CustomPaint(
        painter: _FileSegmentsPainter(
          total: file.totalSize,
          segments: file.segments,
          track: colors.mutedSurface,
          downloaded: color,
        ),
      ),
    );
  }
}

/// 一次绘制所有分段，避免为每个区间创建和布局单独的组件。
class _FileSegmentsPainter extends CustomPainter {
  const _FileSegmentsPainter({
    required this.total,
    required this.segments,
    required this.track,
    required this.downloaded,
  });

  final int total;
  final List<FileSegment> segments;
  final Color track;
  final Color downloaded;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final paint = Paint()..color = track;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(bounds, const Radius.circular(2)));
    canvas.drawRect(bounds, paint);
    for (final segment in segments) {
      if (segment.status == FileSegmentStatus.pending) continue;
      final start = segment.start.clamp(0, total);
      final end = segment.end.clamp(0, total);
      if (end <= start) continue;
      paint.color = downloaded;
      canvas.drawRect(Rect.fromLTRB(size.width * start / total, 0, size.width * end / total, size.height), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FileSegmentsPainter oldDelegate) =>
      total != oldDelegate.total ||
      track != oldDelegate.track ||
      downloaded != oldDelegate.downloaded ||
      !listEquals(segments, oldDelegate.segments);
}
