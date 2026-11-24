import 'package:cupertino_ui/cupertino_ui.dart';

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
  });

  final String placeholder;
  final ValueChanged<String> onQueryChanged;
  final String? secondaryLabel;
  final VoidCallback? onSelectAll;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: CupertinoSearchTextField(
              placeholder: placeholder,
              backgroundColor: colors.surface,
              style: TextStyle(color: colors.label, fontSize: 16, fontWeight: FontWeight.w500),
              placeholderStyle: TextStyle(
                color: colors.secondary,
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
              onChanged: onQueryChanged,
            ),
          ),
          if (secondaryLabel != null) ...[
            const SizedBox(width: 6),
            _action('全选', colors, onSelectAll),
            const SizedBox(width: 6),
            _action(secondaryLabel!, colors, onSecondary),
          ],
        ],
      ),
    );
  }

  Widget _action(String label, AppColors colors, VoidCallback? callback) => CupertinoButton.filled(
    borderRadius: const BorderRadius.all(Radius.circular(8)),
    color: colors.mutedSurface,
    disabledColor: colors.mutedSurface,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    minimumSize: const Size(44, 0),
    foregroundColor: callback == null ? colors.disabled : colors.onMutedSurface,
    onPressed: callback,
    child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
  );
}
