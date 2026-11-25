import 'package:cupertino_ui/cupertino_ui.dart';

import '../utils/app_colors.dart';
import 'file_list_row.dart';

/// 共用的惰性滚动容器，调用方决定条目是当前目录还是展开后的树形节点。
class FileList extends StatelessWidget {
  const FileList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.depthAt,
    this.onRefresh,
    this.fullWidth = false,
    this.topInset = 0,
    this.bottomInset = 0,
    this.emptyMessage = '没有匹配的文件',
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final int Function(int index)? depthAt;
  final Future<void> Function()? onRefresh;
  final bool fullWidth;
  final double topInset;
  final double bottomInset;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors(context);
    final empty = Center(
      child: Text(emptyMessage, style: TextStyle(color: colors.secondary, fontSize: 13)),
    );
    final refresh = onRefresh;
    if (itemCount == 0 && refresh == null && topInset == 0 && bottomInset == 0) return empty;

    final list = CustomScrollView(
      physics: refresh == null ? null : const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        if (topInset > 0) SliverToBoxAdapter(child: SizedBox(height: topInset)),
        if (refresh != null) CupertinoSliverRefreshControl(onRefresh: refresh),
        if (itemCount == 0)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: empty,
            ),
          )
        else if (fullWidth)
          SliverList.builder(itemCount: itemCount, itemBuilder: itemBuilder)
        else
          SliverList.separated(
            itemCount: itemCount,
            itemBuilder: itemBuilder,
            separatorBuilder: (_, index) => Padding(
              padding: EdgeInsetsDirectional.only(start: FileListRow.titleInset(depthAt?.call(index) ?? 0)),
              child: SizedBox(height: 0.5, child: ColoredBox(color: colors.separator)),
            ),
          ),
        if (itemCount > 0 && bottomInset > 0) SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
      ],
    );
    if (itemCount == 0 || fullWidth) return list;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: ColoredBox(color: colors.surface, child: list),
    );
  }
}
