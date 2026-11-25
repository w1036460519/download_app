import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../utils/app_colors.dart';

/// 文件和任务列表共用的搜索及批量选择操作。
class ListSearchBar extends StatelessWidget {
  const ListSearchBar({
    super.key,
    required this.placeholder,
    required this.onQueryChanged,
    this.secondaryLabel,
    this.onSelectAll,
    this.onSecondary,
    this.glass = false,
    this.glassHeight = 44,
    this.allSelected = false,
  });

  final String placeholder;
  final ValueChanged<String> onQueryChanged;
  final String? secondaryLabel;
  final VoidCallback? onSelectAll;
  final VoidCallback? onSecondary;
  final bool glass;
  final bool allSelected;

  final double glassHeight;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: glass
              ? GlassSearchBar(
                  placeholder: placeholder,
                  onChanged: onQueryChanged,
                  height: glassHeight,
                  surfaceStyle: GlassSurfaceStyle.glass,
                  textStyle: TextStyle(color: colors.label, fontSize: 16, fontWeight: FontWeight.w500),
                  placeholderStyle: TextStyle(color: colors.secondary, fontSize: 16),
                )
              : CupertinoSearchTextField(
                  placeholder: placeholder,
                  backgroundColor: colors.surface,
                  style: TextStyle(color: colors.label, fontSize: 16, fontWeight: FontWeight.w500),
                  placeholderStyle: TextStyle(color: colors.secondary, fontSize: 16, fontWeight: FontWeight.w500),
                  onChanged: onQueryChanged,
                ),
        ),
        if (secondaryLabel case final String label) ...[
          const SizedBox(width: 6),
          if (glass)
          _action(context, allSelected ? '取消全选' : '全选', colors, allSelected ? onSecondary : onSelectAll)
          else ...[
            _action(context, '全选', colors, onSelectAll),
            const SizedBox(width: 6),
            _action(context, label, colors, onSecondary),
          ],
        ],
      ],
    );
    return glass ? SizedBox(height: glassHeight, child: row) : IntrinsicHeight(child: row);
  }

  Widget _action(BuildContext context, String label, AppColors colors, VoidCallback? callback) {
    const style = TextStyle(fontSize: 13, fontWeight: FontWeight.w500);
    if (glass) {
      return GlassButton.custom(
        height: glassHeight,
        shape: LiquidRoundedRectangle(borderRadius: glassHeight / 2),
        enabled: callback != null,
        onTap: () => callback?.call(),
        label: label,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Center(
            child: Text(label, style: CupertinoTheme.of(context).textTheme.textStyle),
          ),
        ),
      );
    }
    return CupertinoButton.filled(
      borderRadius: const BorderRadius.all(Radius.circular(8)),
      color: colors.mutedSurface,
      disabledColor: colors.mutedSurface,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      minimumSize: const Size(44, 0),
      foregroundColor: callback == null ? colors.disabled : colors.onMutedSurface,
      onPressed: callback,
      child: Text(label, style: style),
    );
  }
}
