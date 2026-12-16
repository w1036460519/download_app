import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../engine/models/task_file.dart';
import '../utils/format_util.dart';
import '../utils/app_colors.dart';
import '../utils/file_icon.dart';

enum FileCategory {
  video('视频'),
  image('图片'),
  other('其他');

  const FileCategory(this.label);

  final String label;

  Color color(AppColors colors) => switch (this) {
    video => colors.videoAccent,
    image => colors.imageAccent,
    other => colors.unknownAccent,
  };

  static FileCategory of(TaskFile file) {
    if (file.isDirectory) return other;
    return switch (FileIcon.kindOf(file.name)) {
      'video' => video,
      'image' => image,
      _ => other,
    };
  }
}

/// 文件分类统计和筛选。
class FileOperations extends StatelessWidget {
  const FileOperations({super.key, required this.files, required this.category, required this.onCategoryChanged});

  final List<TaskFile> files;
  final FileCategory? category;
  final ValueChanged<FileCategory?> onCategoryChanged;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors(context);
    final Map<FileCategory, int> sizes = {for (final item in FileCategory.values) item: 0};
    for (final TaskFile file in files) {
      final FileCategory item = FileCategory.of(file);
      sizes[item] = sizes[item]! + file.totalSize;
    }
    final segments = FileCategory.values.where((item) => sizes[item]! > 0).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 4,
            child: ColoredBox(
              color: segments.isEmpty ? colors.mutedSurface : CupertinoColors.transparent,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int index = 0; index < segments.length; index++) ...[
                    if (index > 0) const SizedBox(width: 2),
                    Expanded(
                      flex: sizes[segments[index]]!,
                      child: ColoredBox(color: segments[index].color(colors)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (final FileCategory category in FileCategory.values)
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '● ',
                      style: TextStyle(color: category.color(colors)),
                    ),
                    TextSpan(
                      text: '${category.label} ${FormatUtil.size(sizes[category]!)}',
                      style: TextStyle(fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
                style: TextStyle(color: colors.secondary, fontSize: 12),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FileCategoryFilters(files: files, category: category, onCategoryChanged: onCategoryChanged),
        ),
      ],
    );
  }
}

class FileCategoryFilters extends StatelessWidget {
  const FileCategoryFilters({super.key, required this.files, required this.category, required this.onCategoryChanged});

  final List<TaskFile> files;
  final FileCategory? category;
  final ValueChanged<FileCategory?> onCategoryChanged;

  @override
  Widget build(BuildContext context) {
    final counts = {for (final item in FileCategory.values) item: 0};
    for (final file in files) {
      final item = FileCategory.of(file);
      counts[item] = counts[item]! + 1;
    }
    const filters = <FileCategory?>[null, ...FileCategory.values];
    String label(FileCategory? filter) => '${filter?.label ?? '全部'} ${filter == null ? files.length : counts[filter]}';
    return GlassSegmentedControl.scrollable(
      height: 36,
      borderRadius: 8,
      selectedTextStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      unselectedTextStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      labelPadding: const EdgeInsets.symmetric(horizontal: 16),
      segments: [for (final filter in filters) GlassSegment(label: label(filter))],
      selectedIndex: filters.indexOf(category),
      onSegmentSelected: (index) => onCategoryChanged(filters[index]),
    );
  }
}
