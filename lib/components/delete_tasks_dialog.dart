import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;

/// 返回是否同时删除文件，取消时返回 null。
Future<bool?> confirmTaskDeletion(BuildContext context, int taskCount) {
  assert(taskCount > 0);
  var deleteFiles = false;
  return showCupertinoDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        void selectFiles(bool value) {
          HapticFeedback.selectionClick();
          setState(() => deleteFiles = value);
        }

        return CupertinoAlertDialog(
          title: Text(taskCount == 1 ? '删除任务' : '删除 $taskCount 项任务'),
          content: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () => selectFiles(!deleteFiles),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Semantics(
                  label: '同时删除文件',
                  child: CupertinoCheckbox(value: deleteFiles, onChanged: (value) => selectFiles(value ?? false)),
                ),
                const Flexible(child: ExcludeSemantics(child: Text('同时删除文件'))),
              ],
            ),
          ),
          actions: [
            CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: const Text('取消')),
            CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: () {
                HapticFeedback.mediumImpact();
                Navigator.pop(context, deleteFiles);
              },
              child: const Text('删除'),
            ),
          ],
        );
      },
    ),
  );
}
