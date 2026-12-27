import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../utils/app_colors.dart';
import 'list_selection_checkbox.dart';

/// 返回是否同时删除文件，取消时返回 null。
Future<bool?> confirmTaskDeletion(BuildContext context, int taskCount) {
  assert(taskCount > 0);
  final navigator = Navigator.of(context, rootNavigator: true);
  var deleteFiles = false;
  return GlassDialog.show<bool>(
    context: context,
    title: taskCount == 1 ? '删除任务' : '删除 $taskCount 项任务',
    content: TaskDeletionOptions(onChanged: (value) => deleteFiles = value),
    actions: [
      GlassDialogAction(label: '取消', onPressed: () => navigator.pop()),
      GlassDialogAction(
        label: '删除',
        foregroundColor: AppColors(context).destructive,
        onPressed: () {
          HapticFeedback.mediumImpact();
          navigator.pop(deleteFiles);
        },
      ),
    ],
  );
}

/// 两端共用删除选项，默认保留全部下载文件。
class TaskDeletionOptions extends StatefulWidget {
  const TaskDeletionOptions({super.key, required this.onChanged});

  final ValueChanged<bool> onChanged;

  @override
  State<TaskDeletionOptions> createState() => _TaskDeletionOptionsState();
}

class _TaskDeletionOptionsState extends State<TaskDeletionOptions> {
  bool deleteFiles = false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    return Semantics(
      checked: deleteFiles,
      child: CupertinoButton(
        minimumSize: const Size(44, 44),
        padding: EdgeInsets.zero,
        onPressed: () {
          HapticFeedback.selectionClick();
          setState(() => deleteFiles = !deleteFiles);
          widget.onChanged(deleteFiles);
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            ListSelectionIcon(value: deleteFiles, activeColor: colors.action),
            Flexible(
              child: Text('同时删除文件', style: TextStyle(fontSize: 15, color: colors.label)),
            ),
          ],
        ),
      ),
    );
  }
}
