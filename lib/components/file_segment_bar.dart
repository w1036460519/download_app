import 'package:cupertino_ui/cupertino_ui.dart';

import '../engine/models/task_file.dart';
import '../utils/app_colors.dart';

/// 显示文件已下载和失败的字节区间。
class FileSegmentBar extends StatelessWidget {
  const FileSegmentBar({super.key, required this.file});

  final TaskFile file;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 4,
        child: LayoutBuilder(
          builder: (context, constraints) => Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: colors.mutedSurface),
              // BT 只提供文件已下载字节数，按与百分比相同的比例展示。
              if (file.segments.isEmpty && file.totalSize > 0)
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: ((file.totalDone ?? 0) / file.totalSize).clamp(0.0, 1.0),
                  child: ColoredBox(color: colors.action),
                ),
              // 区间结束字节也属于该分段，绘制宽度时转换成开区间。
              for (final FileSegment segment in file.segments)
                if (file.totalSize > 0 &&
                    segment.status != FileSegmentStatus.notDownloaded &&
                    segment.end >= segment.start &&
                    segment.start < file.totalSize &&
                    segment.end >= 0)
                  Positioned(
                    left: constraints.maxWidth * segment.start.clamp(0, file.totalSize) / file.totalSize,
                    right:
                        constraints.maxWidth *
                        (file.totalSize - (segment.end + 1).clamp(0, file.totalSize)) /
                        file.totalSize,
                    top: 0,
                    bottom: 0,
                    child: ColoredBox(
                      color: segment.status == FileSegmentStatus.downloaded ? colors.action : colors.error,
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
