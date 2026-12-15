import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../mobile/file_import.dart';
import '../utils/app_colors.dart';
import '../utils/format_util.dart';

Future<bool?> chooseImportType(BuildContext context) async {
  bool? folder;
  await showGlassConfirmationDialog<void>(
    context: context,
    title: '导入到下载目录',
    cancelLabel: '取消',
    actions: [
      GlassConfirmationDialogAction(
        label: '导入文件',
        icon: const Icon(CupertinoIcons.doc),
        onPressed: () => folder = false,
      ),
      GlassConfirmationDialogAction(
        label: '导入文件夹',
        icon: const Icon(CupertinoIcons.folder),
        onPressed: () => folder = true,
      ),
    ],
  );
  return folder;
}

class FileImportCard extends StatelessWidget {
  const FileImportCard({super.key});
  @override
  Widget build(BuildContext context) {
    final job = FileImport.instance;
    final colors = AppColors(context);
    return ListenableBuilder(
      listenable: job,
      builder: (context, _) {
        final active = job.busy.value;
        final fraction = job.fraction;
        if (!active && job.message == null) return const SizedBox.shrink();
        final title = job.cancelling
            ? '正在取消…'
            : job.scanning
            ? '正在扫描文件 · ${job.count}'
            : '正在导入 · ${job.completed} / ${job.count}';
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: GlassContainer.card(
            surfaceStyle: GlassSurfaceStyle.solid,
            color: colors.surface,
            shape: const LiquidRoundedRectangle(borderRadius: 14),
            padding: const EdgeInsets.fromLTRB(14, 4, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (active && fraction == null) ...[
                      const CupertinoActivityIndicator(radius: 8),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(active ? title : job.message!, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      onPressed: active ? (job.cancelling ? null : job.cancel) : job.dismiss,
                      child: active
                          ? const Text('取消')
                          : const Icon(CupertinoIcons.xmark, size: 18, semanticLabel: '关闭'),
                    ),
                  ],
                ),
                if (active) ...[
                  if (job.name.isNotEmpty)
                    Text(job.name, overflow: TextOverflow.ellipsis, maxLines: 1, style: colors.itemMetadataStyle),
                  if (fraction != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: CupertinoLinearActivityIndicator(progress: fraction, height: 4, color: colors.action),
                    ),
                  if (!job.scanning)
                    Wrap(
                      spacing: 10,
                      children: [
                        Text(
                          job.total < 0
                              ? FormatUtil.size(job.copied)
                              : '${FormatUtil.size(job.copied)} / ${FormatUtil.size(job.total)}',
                          style: colors.itemMetadataStyle,
                        ),
                        if (job.total > 0)
                          Text(FormatUtil.fileProgress(job.copied, job.total), style: colors.itemMetadataStyle),
                        if (job.speed > 0) Text(FormatUtil.speed(job.speed), style: colors.itemMetadataStyle),
                        if (job.speed > 0 && job.total > job.copied)
                          Text(
                            '剩余${FormatUtil.eta(remainingBytes: job.total - job.copied, bytesPerSec: job.speed)}',
                            style: colors.itemMetadataStyle,
                          ),
                      ],
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
