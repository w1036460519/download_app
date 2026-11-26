import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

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

        return GestureDetector(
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
