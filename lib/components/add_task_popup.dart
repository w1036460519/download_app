import 'package:cupertino_ui/cupertino_ui.dart';

import '../utils/app_colors.dart';
import 'add_task.dart';
import 'add_task_header.dart';

/// 根据键盘遮挡高度调整移动端底部弹框。
class AddTaskPopup extends StatelessWidget {
  const AddTaskPopup({super.key});

  static Future<bool?> show(BuildContext context) =>
      showCupertinoModalPopup<bool>(context: context, builder: (_) => const AddTaskPopup());

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final double keyboardHeight = MediaQuery.viewInsetsOf(context).bottom.clamp(0.0, constraints.maxHeight);
        final double availableHeight = constraints.maxHeight - keyboardHeight;
        final double height = (constraints.maxHeight * 0.7).clamp(0.0, availableHeight);
        return Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.only(bottom: keyboardHeight),
            child: SizedBox(
              height: height,
              child: ClipRRect(
                borderRadius: const BorderRadius.all(Radius.circular(24)),
                child: ColoredBox(
                  color: AppColors(context).elevatedSurface,
                  child: const Column(
                    children: [
                      AddTaskHeader(),
                      Expanded(child: AddTask(avoidBottomInset: true)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
