import 'package:material_ui/material_ui.dart';

import '../common/colors.dart';
import '../common/control_size.dart';
import '../common/sizes.dart';

/// 桌面端下拉框 — MenuAnchor + MenuItemButton 实现
///
/// 基于 Flutter 官方 MenuAnchor 组件，关闭逻辑（点击外部、Escape、焦点丢失）
/// 由 MenuAnchor 内部自动处理。
class DesktopDropdown<T> extends StatefulWidget {
  /// 当前选中值
  final T? value;

  /// 可选项列表
  final List<T> items;

  /// 选项显示文本构建器
  final String Function(T) labelBuilder;

  /// 触发按钮显示文本构建器（默认与 [labelBuilder] 相同）
  final String Function(T)? triggerLabelBuilder;

  /// 选中变更回调（为 null 时显示为禁用态）
  final ValueChanged<T?>? onChanged;

  /// 控件尺寸（默认 [ControlSize.defaultSize]）
  final ControlSize size;

  /// 未选中时占位文本
  final String? hint;

  /// 禁用态占位文本
  final String? disabledHint;

  /// 文本样式
  final TextStyle? style;

  /// 亮度（显式传入以避免 MenuAnchor overlay 主题继承问题）
  final Brightness? brightness;

  const DesktopDropdown({
    super.key,
    required this.items,
    required this.labelBuilder,
    this.triggerLabelBuilder,
    this.value,
    this.onChanged,
    this.size = ControlSize.defaultSize,
    this.hint,
    this.disabledHint,
    this.style,
    this.brightness,
  });

  @override
  State<DesktopDropdown<T>> createState() => _DesktopDropdownState<T>();
}

class _DesktopDropdownState<T> extends State<DesktopDropdown<T>> {
  final MenuController _controller = MenuController();
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final brightness = widget.brightness ?? Theme.of(context).brightness;
    final isDisabled = widget.onChanged == null;
    final height = widget.size.popupButtonHeight;
    final textStyle =
        widget.style ??
        TextStyle(
          fontSize: AppleSizes.desktopBody,
          color: AppleColors.label(brightness),
        );

    // 触发按钮背景色：默认卡片色，hover 或弹层打开时高亮
    final isMenuOpen = _controller.isOpen;
    final triggerBg = isDisabled
        ? AppleColors.secondarySystemFill(brightness)
        : _isHovered || isMenuOpen
        ? AppleColors.hoverBackground(brightness)
        : AppleColors.secondaryBackground(brightness);

    return MenuAnchor(
      controller: _controller,
      style: MenuStyle(
        backgroundColor: WidgetStateProperty.all(
          AppleColors.hoverBackground(brightness),
        ),
        shape: WidgetStateProperty.all(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        elevation: WidgetStateProperty.all(16),
        shadowColor: WidgetStateProperty.all(AppleColors.gray6(brightness)),
        padding: WidgetStateProperty.all(
          const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        ),
        // 菜单宽度与按钮等宽：min/max 双约束
        minimumSize: WidgetStateProperty.all(const Size(80, 0)),
        maximumSize: WidgetStateProperty.all(Size.infinite),
      ),
      menuChildren: _buildMenuItems(brightness),
      builder: (context, controller, child) {
        return MouseRegion(
          onEnter: (_) => setState(() => _isHovered = true),
          onExit: (_) => setState(() => _isHovered = false),
          child: GestureDetector(
            onTap: isDisabled
                ? null
                : () {
                    if (controller.isOpen) {
                      controller.close();
                    } else {
                      controller.open();
                    }
                  },
            child: IntrinsicWidth(
              child: Container(
                constraints: const BoxConstraints(minWidth: 80),
                height: height,
                padding: const EdgeInsets.only(left: 10, right: 0),
                decoration: BoxDecoration(
                  color: triggerBg,
                  borderRadius: BorderRadius.circular(
                    AppleSizes.macosControlRadius,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _currentLabel,
                        style: textStyle.copyWith(
                          color: isDisabled
                              ? AppleColors.placeholderText(brightness)
                              : textStyle.color,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: AppleColors.hoverBackground(brightness),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.unfold_more,
                        size: 14,
                        color: isDisabled
                            ? AppleColors.placeholderText(brightness)
                            : AppleColors.label(brightness),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// 构建菜单项
  List<Widget> _buildMenuItems(Brightness brightness) {
    final highlight = AppleColors.highlight(brightness);
    return [
      for (int i = 0; i < widget.items.length; i++)
        MenuItemButton(
          leadingIcon: widget.items[i] == widget.value
              ? const Icon(Icons.check, size: 16)
              : const SizedBox(width: 16),
          onPressed: () {
            _controller.close();
            widget.onChanged?.call(widget.items[i]);
          },
          style: ButtonStyle(
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.hovered) ||
                  states.contains(WidgetState.focused)) {
                return highlight;
              }
              return Colors.transparent;
            }),
            foregroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.hovered) ||
                  states.contains(WidgetState.focused)) {
                return Colors.white;
              }
              return AppleColors.label(brightness);
            }),
            surfaceTintColor: WidgetStateProperty.all(Colors.transparent),
            iconColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.hovered) ||
                  states.contains(WidgetState.focused)) {
                return Colors.white;
              }
              return AppleColors.label(brightness);
            }),
            textStyle: WidgetStateProperty.all(
              TextStyle(fontSize: AppleSizes.desktopBody),
            ),
            minimumSize: WidgetStateProperty.all(const Size(80, 28)),
            maximumSize: WidgetStateProperty.all(Size.infinite),
            padding: WidgetStateProperty.all(
              const EdgeInsets.symmetric(horizontal: 8),
            ),
            shape: WidgetStateProperty.all(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
            ),
          ),
          child: Text(
            widget.labelBuilder(widget.items[i]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ];
  }

  /// 当前显示的文字
  String get _currentLabel {
    if (widget.value != null) {
      return (widget.triggerLabelBuilder ?? widget.labelBuilder)(
        widget.value as T,
      );
    }
    final isDisabled = widget.onChanged == null;
    if (isDisabled && widget.disabledHint != null) {
      return widget.disabledHint!;
    }
    return widget.hint ?? '';
  }
}
