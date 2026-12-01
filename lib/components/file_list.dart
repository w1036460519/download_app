import 'package:cupertino_ui/cupertino_ui.dart';

import '../utils/app_colors.dart';
import 'file_list_row.dart';

/// 共用的惰性滚动容器，用于任务的树形文件列表。
class FileList extends StatelessWidget {
  const FileList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.depthAt,
    this.emptyMessage = '没有匹配的文件',
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final int Function(int index)? depthAt;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors(context);
    final empty = Center(
      child: Text(emptyMessage, style: TextStyle(color: colors.secondary, fontSize: 13)),
    );
    if (itemCount == 0) return empty;

    final list = CustomScrollView(
      slivers: [
        SliverList.separated(
          itemCount: itemCount,
          itemBuilder: itemBuilder,
          separatorBuilder: (_, index) => Padding(
            padding: EdgeInsetsDirectional.only(start: FileListRow.titleInset(depthAt?.call(index) ?? 0)),
            child: SizedBox(height: 0.5, child: ColoredBox(color: colors.separator)),
          ),
        ),
      ],
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: ColoredBox(color: colors.surface, child: list),
    );
  }
}
