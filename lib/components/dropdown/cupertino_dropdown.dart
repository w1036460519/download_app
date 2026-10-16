import 'package:cupertino_ui/cupertino_ui.dart';

/// Cupertino 风格下拉框 — CupertinoButton + CupertinoMenuAnchor + CupertinoMenuItem 实现
///
/// 基于 cupertino_ui 的上下文菜单组件，点击触发按钮弹出 Apple 风格菜单，
/// 关闭逻辑（点击外部、Escape、焦点丢失）由 CupertinoMenuAnchor 内部自动处理。
class CupertinoDropdown<T> extends StatefulWidget {
  /// 当前选中值
  final T? value;

  /// 可选项列表
  final List<T> items;

  /// 选项显示文本构建器（用于菜单项）
  final String Function(T) labelBuilder;

  /// 触发按钮显示文本构建器（默认与 [labelBuilder] 相同）
  final String Function(T)? triggerLabelBuilder;

  /// 选中变更回调
  final ValueChanged<T?>? onChanged;

  const CupertinoDropdown({
    super.key,
    required this.items,
    required this.labelBuilder,
    this.triggerLabelBuilder,
    this.value,
    this.onChanged,
  });

  @override
  State<CupertinoDropdown<T>> createState() => _CupertinoDropdownState<T>();
}

class _CupertinoDropdownState<T> extends State<CupertinoDropdown<T>> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final label = widget.value != null ? (widget.triggerLabelBuilder ?? widget.labelBuilder)(widget.value as T) : '';
    final textTheme = CupertinoTheme.of(context).textTheme;
    final fontSize = textTheme.textStyle.fontSize;
    final textColor = textTheme.textStyle.color;
    final hoverColor = CupertinoColors.tertiarySystemFill.resolveFrom(context);

    return CupertinoMenuAnchor(
      menuChildren: widget.items
          .map(
            (item) => CupertinoMenuItem(
              leading: item == widget.value ? Icon(CupertinoIcons.check_mark, color: textColor, size: fontSize) : null,
              onPressed: widget.onChanged == null ? null : () => widget.onChanged!(item),
              child: Text(widget.labelBuilder(item), style: textTheme.textStyle),
            ),
          )
          .toList(),
      builder: (context, controller, child) {
        return MouseRegion(
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() => _isHovered = false),
          child: CupertinoButton(
            color: _isHovered ? hoverColor : null,
            sizeStyle: CupertinoButtonSize.medium,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            onPressed: widget.onChanged == null
                ? null
                : () {
                    if (controller.isOpen) {
                      controller.close();
                    } else {
                      controller.open();
                    }
                  },
            child: child!,
          ),
        );
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: textTheme.textStyle),
          const SizedBox(width: 4),
          Container(
            decoration: ShapeDecoration(shape: const CircleBorder(), color: _isHovered ? null : hoverColor),
            padding: const EdgeInsets.all(3),
            child: Icon(CupertinoIcons.chevron_up_chevron_down, color: textColor),
          ),
        ],
      ),
    );
  }
}
