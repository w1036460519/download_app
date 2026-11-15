import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import 'download_colors.dart';

/// 添加任务弹窗和对话框共用的标题栏。
class AddTaskHeader extends StatelessWidget {
  const AddTaskHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final DownloadColors colors = DownloadColors(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              foregroundColor: colors.action,
              onPressed: () {
                HapticFeedback.mediumImpact();
                Navigator.maybePop(context);
              },
              child: const Text('取消', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
            ),
          ),
          Expanded(
            child: Text(
              '添加任务',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.label, fontSize: 17, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 64),
        ],
      ),
    );
  }
}
