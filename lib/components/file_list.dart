import 'package:flutter/rendering.dart' show TreeSliverIndentationType;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../utils/app_colors.dart';
import 'file_list_row.dart';

/// 由 Flutter 维护展开节点和滚动范围。缩进交给文件行，分隔线跟随标题。
class FileList<T extends Object> extends StatelessWidget {
  const FileList({super.key, required this.tree, required this.rowBuilder});

  final List<TreeSliverNode<T>> tree;
  final Widget Function(BuildContext, TreeSliverNode<T>) rowBuilder;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    if (tree.isEmpty) {
      return Center(
        child: Text('没有匹配的文件', style: TextStyle(color: colors.secondary, fontSize: 13)),
      );
    }
    final scaler = MediaQuery.textScalerOf(context);
    final height = 18 + (1.55 * (scaler.scale(15) + scaler.scale(12))).clamp(38.0, double.infinity);
    return CustomScrollView(
      primary: false,
      slivers: [
        TreeSliver<T>(
          key: ObjectKey(tree),
          tree: tree,
          indentation: TreeSliverIndentationType.none,
          treeRowExtentBuilder: (_, _) => height,
          treeNodeBuilder: (context, node, _) => Column(
            children: [
              Expanded(child: rowBuilder(context, node as TreeSliverNode<T>)),
              GlassDivider(height: 0.5, indent: FileListRow.titleInset(node.depth ?? 0), color: colors.separator),
            ],
          ),
        ),
      ],
    );
  }
}
