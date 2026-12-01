import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../utils/app_colors.dart';

/// 文件列表的圆形勾选框，图标样式与任务列表一致。
class ListSelectionCheckbox extends StatelessWidget {
  const ListSelectionCheckbox({
    super.key,
    required this.value,
    required this.activeColor,
    required this.onChanged,
    this.tristate = false,
  });

  final bool? value;
  final Color activeColor;
  final ValueChanged<bool?> onChanged;
  final bool tristate;

  @override
  Widget build(BuildContext context) {
    final checkbox = CupertinoCheckbox(
      shape: const CircleBorder(),
      tapTargetSize: const Size(44, 20),
      value: value,
      tristate: tristate,
      activeColor: activeColor,
      side: BorderSide(color: AppColors(context).controlOutline, width: 1.5),
      onChanged: onChanged,
    );

    return Stack(
      alignment: Alignment.center,
      children: [
        // 由原控件保留点击、键盘操作和无障碍语义。
        Opacity(opacity: 0, alwaysIncludeSemantics: true, child: checkbox),
        IgnorePointer(
          child: ListSelectionIcon(value: value, activeColor: activeColor),
        ),
      ],
    );
  }
}

/// 列表与对话框共用的三态勾选图标。
class ListSelectionIcon extends StatelessWidget {
  const ListSelectionIcon({super.key, required this.value, required this.activeColor});

  final bool? value;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    return FaIcon(
      switch (value) {
        true => FontAwesomeIcons.solidCircleCheck,
        false => FontAwesomeIcons.circle,
        null => FontAwesomeIcons.circleMinus,
      },
      size: 20,
      color: value == false ? CupertinoColors.systemGrey.resolveFrom(context) : activeColor,
    );
  }
}
