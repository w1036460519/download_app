import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// 切换排序字段时默认倒序，再次点击同一字段时反转顺序。
GlassMenuItem sortMenuItem({
  bool desktop = false,
  required String title,
  required bool selected,
  required bool ascending,
  required ValueChanged<bool> onChanged,
}) => GlassMenuItem(
  title: title,
  height: desktop ? 34 : 44,
  iconSize: desktop ? 16 : 20,
  titleStyle: desktop ? const TextStyle(fontSize: 13) : null,
  icon: Visibility.maintain(
    visible: selected,
    child: Icon(
      desktop ? (ascending ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down) : CupertinoIcons.check_mark,
    ),
  ),
  trailing: selected && !desktop
      ? Icon(ascending ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down, size: 16)
      : null,
  semanticsSelected: selected,
  semanticLabel: selected ? '$title，${ascending ? '升序' : '降序'}' : title,
  onTap: () {
    HapticFeedback.selectionClick();
    onChanged(selected && !ascending);
  },
);
