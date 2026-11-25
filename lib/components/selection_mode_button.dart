import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../utils/app_colors.dart';

/// 文件和任务列表共用的选择模式入口和完成按钮。
class SelectionModeButton extends StatelessWidget {
  const SelectionModeButton({super.key, required this.selecting, required this.onPressed});

  final bool selecting;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    final action = onPressed;
    return GlassButton.custom(
      width: 44,
      height: 44,
      label: selecting ? '退出选择模式' : '选择',
      enabled: action != null,
      onTap: () {
        HapticFeedback.mediumImpact();
        action?.call();
      },
      child: selecting
          ? Icon(CupertinoIcons.xmark, size: 22, color: colors.label)
          : SvgPicture.asset(
              'assets/icons/copy-check.svg',
              width: 26,
              height: 26,
              colorFilter: ColorFilter.mode(colors.secondary, BlendMode.srcIn),
            ),
    );
  }
}
