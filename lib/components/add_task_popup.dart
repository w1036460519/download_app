import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'add_task.dart';
import 'add_task_header.dart';

/// 移动端添加面板默认显示七成高度，输入框聚焦时由 Glass 自动展开。
class AddTaskPopup extends StatelessWidget {
  const AddTaskPopup({super.key});

  static Future<bool?> show(BuildContext context, {GlassMorphAnchor? anchor}) => GlassModalSheet.show<bool>(
    context: context,
    morphFrom: anchor,
    halfSize: .7,
    fullSize: .9,
    barrierLabel: '关闭添加任务',
    builder: (_) => const AddTaskPopup(),
  );

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const AddTaskHeader(),
      Expanded(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: const AddTask(avoidBottomInset: true),
        ),
      ),
    ],
  );
}
