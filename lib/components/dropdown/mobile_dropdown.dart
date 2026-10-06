import 'package:material_ui/material_ui.dart';

/// 移动端下拉框 — 封装 Material DropdownMenu
///
/// 对外接口与 [DesktopDropdown] 保持一致，供 [AdaptDropdown] 统一调度。
class MobileDropdown<T> extends StatelessWidget {
  /// 当前选中值（可为 null，显示 hint）
  final T? value;

  /// 可选项列表
  final List<T> items;

  /// 选项显示文本构建器
  final String Function(T) labelBuilder;

  /// 选中变更回调
  final ValueChanged<T?>? onChanged;

  /// 未选中时占位文本
  final String? hint;

  /// 文本样式
  final TextStyle? style;

  /// 按钮宽度（默认 120）
  final double width;

  const MobileDropdown({
    super.key,
    required this.items,
    required this.labelBuilder,
    this.value,
    this.onChanged,
    this.hint,
    this.style,
    this.width = 120,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownMenu<T>(
      width: width,
      initialSelection: value,
      selectOnly: true,
      hintText: hint,
      textStyle: style,
      dropdownMenuEntries: items
          .map(
            (item) => DropdownMenuEntry(value: item, label: labelBuilder(item)),
          )
          .toList(),
      onSelected: (v) {
        onChanged?.call(v);
      },
    );
  }
}
