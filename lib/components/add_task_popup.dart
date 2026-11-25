import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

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
        final double height = (constraints.maxHeight * 0.6).clamp(0.0, availableHeight);
        return Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.only(bottom: keyboardHeight),
            child: SizedBox(
              height: height,
              child: GlassContainer(
                shape: const LiquidRoundedSuperellipse(borderRadius: 24),
                useOwnLayer: true,
                clipBehavior: Clip.antiAlias,
                child: const Column(
                  children: [
                    AddTaskHeader(),
                    Expanded(child: AddTask(avoidBottomInset: true)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
