import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'list_selection_checkbox.dart';

/// 返回是否同时删除文件，取消时返回 null。
Future<bool?> confirmTaskDeletion(BuildContext context, int taskCount) {
  assert(taskCount > 0);
  final navigator = Navigator.of(context, rootNavigator: true);
  var deleteFiles = false;
  return GlassDialog.show<bool>(
    context: context,
    title: taskCount == 1 ? '删除任务' : '删除 $taskCount 项任务',
    content: StatefulBuilder(
      builder: (context, setState) {
        void selectFiles(bool value) {
          HapticFeedback.selectionClick();
          setState(() => deleteFiles = value);
        }

        return Semantics(
          checked: deleteFiles,
          child: CupertinoButton(
            minimumSize: const Size(44, 44),
            padding: EdgeInsets.zero,
            onPressed: () => selectFiles(!deleteFiles),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                ListSelectionIcon(
                  value: deleteFiles,
                  activeColor: CupertinoColors.systemBlue.resolveFrom(context),
                ),
                Flexible(child: Text('同时删除文件', style: DefaultTextStyle.of(context).style)),
              ],
            ),
          ),
        );
      },
    ),
    actions: [
      GlassDialogAction(label: '取消', onPressed: () => navigator.pop()),
      GlassDialogAction(
        label: '删除',
        isDestructive: true,
        onPressed: () {
          HapticFeedback.mediumImpact();
          navigator.pop(deleteFiles);
        },
      ),
    ],
  );
}
