import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_svg/flutter_svg.dart';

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
    final entryColor = action == null ? colors.disabled : colors.secondary;
    return SizedBox(
      width: 36,
      height: 36,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size.square(36),
        borderRadius: BorderRadius.circular(18),
        color: selecting ? colors.action : null,
        disabledColor: selecting ? colors.mutedSurface : CupertinoColors.transparent,
        foregroundColor: action == null
            ? colors.disabled
            : selecting
            ? colors.onFilledAction
            : entryColor,
        onPressed: action == null
            ? null
            : () {
                HapticFeedback.mediumImpact();
                action();
              },
        child: selecting
            ? const Icon(CupertinoIcons.checkmark, size: 18, semanticLabel: '完成')
            : SvgPicture.asset(
                'assets/icons/copy-check.svg',
                width: 26,
                height: 26,
                colorFilter: ColorFilter.mode(entryColor, BlendMode.srcIn),
                semanticsLabel: '选择',
              ),
      ),
    );
  }
}
