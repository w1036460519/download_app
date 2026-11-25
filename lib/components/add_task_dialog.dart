import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'add_task.dart';
import 'add_task_header.dart';

/// 在桌面窗口中居中显示添加任务表单。
class AddTaskDialog extends StatelessWidget {
  const AddTaskDialog({super.key});

  static Future<bool?> show(BuildContext context) =>
      showCupertinoDialog<bool>(context: context, barrierDismissible: true, builder: (_) => const AddTaskDialog());

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Center(
        child: SizedBox(
          width: 520,
          height: 480,
          child: GlassContainer(
            shape: const LiquidRoundedSuperellipse(borderRadius: 24),
            useOwnLayer: true,
            clipBehavior: Clip.antiAlias,
            child: const Column(
              children: [
                AddTaskHeader(),
                Expanded(child: AddTask()),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
