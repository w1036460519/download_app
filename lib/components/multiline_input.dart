import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../utils/app_colors.dart';

/// 多行文本编辑块。只有文本变化时才通知调用方解析。
class MultilineInput extends StatefulWidget {
  const MultilineInput({
    super.key,
    required this.controller,
    required this.placeholder,
    required this.onChanged,
    this.enabled = true,
    this.glass = false,
    this.keyboardVisible,
  });

  final TextEditingController controller;
  final String placeholder;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final bool glass;

  /// 外层已消费键盘遮挡时，传入消费前读到的状态。
  final bool? keyboardVisible;

  @override
  State<MultilineInput> createState() => _MultilineInputState();
}

class _MultilineInputState extends State<MultilineInput> {
  final FocusNode _focus = FocusNode();
  late String _lastText;
  String? _pasteError;

  TextEditingController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _lastText = _controller.text;
    _controller.addListener(_handleChange);
  }

  @override
  void didUpdateWidget(covariant MultilineInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.controller, _controller)) return;
    oldWidget.controller.removeListener(_handleChange);
    _lastText = _controller.text;
    _controller.addListener(_handleChange);
  }

  @override
  void dispose() {
    _controller.removeListener(_handleChange);
    _focus.dispose();
    super.dispose();
  }

  void _handleChange() {
    final String text = _controller.text;
    if (text == _lastText) return;
    final actionsChanged = text.isEmpty != _lastText.isEmpty;
    _lastText = text;
    if (actionsChanged || _pasteError != null) setState(() => _pasteError = null);
    widget.onChanged(text);
  }

  /// 删除当前行
  void _deleteCurrentLine() {
    final String text = _controller.text;
    if (text.isEmpty) return;
    final int cursor = _controller.selection.isValid
        ? _controller.selection.extentOffset.clamp(0, text.length)
        : text.length;
    final int start = cursor == 0 ? 0 : text.lastIndexOf('\n', cursor - 1) + 1;
    final int nextBreak = text.indexOf('\n', cursor);
    int from = start;
    final int end = nextBreak < 0 ? text.length : nextBreak + 1;
    // 删除末行时一并移除前面的换行符。
    if (nextBreak < 0 && from > 0) from--;
    final String updated = text.replaceRange(from, end, '');
    _controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: from),
    );
  }

  /// 插入数据 插入换行符
  void _insertText(String value) {
    final String text = _controller.text;
    final TextSelection selection = _controller.selection;
    final int start = selection.isValid ? selection.start.clamp(0, text.length) : text.length;
    final int end = selection.isValid ? selection.end.clamp(0, text.length) : start;
    _controller.value = TextEditingValue(
      text: text.replaceRange(start, end, value),
      selection: TextSelection.collapsed(offset: start + value.length),
    );
  }

  /// 粘贴
  Future<void> _paste() async {
    try {
      final String? text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (!mounted || !widget.enabled || text == null || text.isEmpty) return;
      _insertText(text.replaceAll('\r\n', '\n').replaceAll('\r', '\n'));
    } catch (error) {
      if (mounted) setState(() => _pasteError = '无法读取剪贴板：$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors(context);
    final bool keyboardVisible = widget.keyboardVisible ?? (MediaQuery.viewInsetsOf(context).bottom > 0);
    final bool hasText = _controller.text.isNotEmpty;
    final editor = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: CupertinoTextField(
            // 管理输入文本和光标选区。
            controller: _controller,
            // 管理输入框焦点，用于主动收起键盘。
            focusNode: _focus,
            // 输入为空时显示批量添加提示。
            placeholder: widget.placeholder,
            enabled: widget.enabled,
            style: TextStyle(color: colors.label, fontSize: 17),
            placeholderStyle: TextStyle(color: colors.secondary, fontSize: 17),
            cursorColor: colors.action,
            // 填满工具栏上方的剩余空间，长文本在输入框内滚动。
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            // 由外层容器绘制输入区背景。
            decoration: null,
            // 在文字四周预留四个逻辑像素。
            padding: const EdgeInsets.all(4),
            // 使用多行输入键盘。
            keyboardType: TextInputType.multiline,
            // 完成键用于收起键盘，工具栏提供换行。
            textInputAction: TextInputAction.done,
            // 关闭自动纠错，避免改写地址。
            autocorrect: false,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _button(colors, '换行', () => _insertText('\n')),
                  _button(colors, '删除行', hasText ? _deleteCurrentLine : null, color: colors.destructiveLabel),
                  _button(colors, '清空', hasText ? _controller.clear : null, color: colors.destructiveLabel),
                  _button(colors, '粘贴', _paste),
                ],
              ),
            ),
            if (keyboardVisible && widget.glass)
              GlassIconButton(
                icon: const Icon(CupertinoIcons.keyboard_chevron_compact_down),
                size: 36,
                semanticLabel: '收起键盘',
                onPressed: _focus.unfocus,
              )
            else if (keyboardVisible)
              CupertinoButton(
                sizeStyle: CupertinoButtonSize.small,
                borderRadius: const BorderRadius.all(Radius.circular(8)),
                color: colors.mutedSurface,
                foregroundColor: colors.onMutedSurface,
                onPressed: _focus.unfocus,
                child: const Icon(CupertinoIcons.keyboard_chevron_compact_down, semanticLabel: '收起键盘'),
              ),
          ],
        ),
        if (_pasteError case final String error) Text(error, style: TextStyle(fontSize: 13, color: colors.error)),
      ],
    );
    if (widget.glass) {
      return GlassContainer.card(
        shape: const LiquidRoundedSuperellipse(borderRadius: 20),
        padding: const EdgeInsets.all(12),
        child: editor,
      );
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(18)),
      child: editor,
    );
  }

  Widget _button(AppColors colors, String label, VoidCallback? action, {Color? color}) {
    final enabled = widget.enabled && action != null;
    if (widget.glass) {
      return GlassButton.custom(
        height: 36,
        shape: const LiquidRoundedRectangle(borderRadius: 18),
        enabled: enabled,
        onTap: action ?? () {},
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11),
          child: Text(
            label,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: color ?? colors.label),
          ),
        ),
      );
    }
    return CupertinoButton(
      sizeStyle: CupertinoButtonSize.small,
      borderRadius: const BorderRadius.all(Radius.circular(8)),
      color: colors.mutedSurface,
      disabledColor: colors.mutedSurface,
      foregroundColor: enabled ? (color ?? colors.onMutedSurface) : colors.disabled,
      onPressed: widget.enabled ? action : null,
      child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
    );
  }
}
