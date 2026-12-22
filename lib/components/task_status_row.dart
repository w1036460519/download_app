import 'package:cupertino_ui/cupertino_ui.dart';

import '../task_status.dart';
import '../utils/app_colors.dart';
import '../utils/format_util.dart';

/// 任务列表和详情共用的状态、大小和进度信息行。
class TaskStatusRow extends StatelessWidget {
  const TaskStatusRow({
    super.key,
    required this.status,
    required this.size,
    this.downloadRate,
    this.statusHint,
    this.percent = '',
  });

  final TaskStatus status;
  final String size;
  final int? downloadRate;
  final String percent;
  final String? statusHint;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    final statusLabel = statusHint ?? (status == TaskStatus.completed ? '完成' : status.description);
    final accent = colors.taskStatusColor(status, text: true);
    final detailStyle = colors.itemMetadataStyle;
    final rate = downloadRate;
    final speed = rate == null ? '' : FormatUtil.speed(rate);
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, left) => Row(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: left.maxWidth / 2),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      child: Text(
                        '● $statusLabel',
                        semanticsLabel: statusLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: detailStyle.copyWith(color: accent, fontSize: 12, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(size, maxLines: 1, overflow: TextOverflow.ellipsis, style: detailStyle),
                  ),
                ],
              ),
            ),
          ),
          if (speed.isNotEmpty || percent.isNotEmpty) ...[
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
              child: Text.rich(
                TextSpan(
                  children: [
                    if (speed.isNotEmpty) ...[
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Icon(
                          CupertinoIcons.arrow_down,
                          size: 11,
                          color: colors.secondary,
                          semanticLabel: '下载速度',
                        ),
                      ),
                      TextSpan(text: ' $speed'),
                    ],
                    if (speed.isNotEmpty && percent.isNotEmpty) const TextSpan(text: ' · '),
                    if (percent.isNotEmpty) TextSpan(text: percent),
                  ],
                ),
                textAlign: TextAlign.end,
                textWidthBasis: TextWidthBasis.longestLine,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: detailStyle,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
