import 'package:cupertino_ui/cupertino_ui.dart';

import '../utils/app_colors.dart';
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
          child: ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(24)),
            child: ColoredBox(
              color: AppColors(context).elevatedSurface,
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
    ),
  );
}
