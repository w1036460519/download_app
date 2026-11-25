import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../utils/app_colors.dart';

/// 添加任务弹窗和对话框共用的标题栏。
class AddTaskHeader extends StatelessWidget {
  const AddTaskHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          const SizedBox(width: 64),
          Expanded(
            child: Text(
              '添加任务',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.label, fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
          SizedBox(
            width: 64,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: GlassIconButton(
                icon: const Icon(CupertinoIcons.xmark),
                semanticLabel: '取消',
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  Navigator.maybePop(context);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
