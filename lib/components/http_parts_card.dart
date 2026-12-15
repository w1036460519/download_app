import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';

import '../engine/models/task_snapshot.dart';
import '../utils/app_colors.dart';
import '../utils/format_util.dart';

/// 每一行对应固定的文件区间，续传时不随连接数量变化。
class HttpPartsCard extends StatelessWidget {
  const HttpPartsCard({super.key, required this.parts});

  final List<HttpPart> parts;

  @override
  Widget build(BuildContext context) => Provider.value(
    value: parts,
    updateShouldNotify: (previous, next) => !listEquals(previous, next),
    child: const GlassContainer(
      shape: LiquidRoundedRectangle(borderRadius: 14),
      padding: EdgeInsets.all(14),
      child: RepaintBoundary(child: Builder(builder: _table)),
    ),
  );

  static Widget _table(BuildContext context) {
    final parts = context.watch<List<HttpPart>>();
    final colors = AppColors(context);
    final finished = parts.where((part) => part.downloaded == part.end - part.start).length;
    return Column(
      spacing: 12,
      children: [
        Row(
          children: [
            Expanded(child: Text('多线程下载', style: colors.itemNameStyle)),
            Text('已完成 $finished/${parts.length}', style: colors.itemMetadataStyle),
          ],
        ),
        Table(
          columnWidths: const {1: IntrinsicColumnWidth()},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [for (final (index, part) in parts.indexed) _part(context, colors, index + 1, part)],
        ),
      ],
    );
  }

  static TableRow _part(BuildContext context, AppColors colors, int number, HttpPart part) {
    final size = part.end - part.start;
    final percent = FormatUtil.fileProgress(part.downloaded, size);
    final color = part.downloaded == size
        ? CupertinoColors.systemGreen.resolveFrom(context)
        : CupertinoColors.systemBlue.resolveFrom(context);
    return TableRow(
      children: [
        ExcludeSemantics(
          child: CupertinoLinearActivityIndicator(height: 4, progress: part.fraction, color: color),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 12, top: 5, bottom: 5),
          child: Text(
            percent,
            textAlign: TextAlign.right,
            semanticsLabel: '第 $number 个分片，$percent',
            style: colors.itemMetadataStyle,
          ),
        ),
      ],
    );
  }
}
