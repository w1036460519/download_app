import 'package:cupertino_ui/cupertino_ui.dart';

import '../download_task.dart';
import '../engine/download_engine_binding.dart';
import '../task_status.dart';
import '../utils/app_colors.dart';

/// 设置相对调度优先级。共享限速和下载名额仍由内核统一管理。
class TaskPriorityControl extends StatefulWidget {
  const TaskPriorityControl({super.key, required this.task, required this.priority});
  final DownloadTask task;
  final int priority;

  @override
  State<TaskPriorityControl> createState() => _TaskPriorityControlState();
}

class _TaskPriorityControlState extends State<TaskPriorityControl> {
  static const _levels = {0: '普通', 1: '优先', 2: '最高'};
  bool _busy = false;
  String? _error;

  @override
  void didUpdateWidget(TaskPriorityControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.task.key != widget.task.key) {
      _busy = false;
      _error = null;
    }
  }

  Future<void> _set(int? value) async {
    final key = widget.task.key;
    if (key == null || value == null || value == widget.priority || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await DownloadEngineBinding.setPriority(key, value);
    if (!mounted || widget.task.key != key) return;
    // 只显示回执错误。成功后的实际优先级由对应任务的变更通知给出。
    setState(() {
      _busy = false;
      if (!result.isSuccess) _error = result.message.isEmpty ? '设置优先级失败' : result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.task.key?.kernelId == null || widget.task.taskStatus == TaskStatus.deleting) {
      return const SizedBox.shrink();
    }
    final colors = AppColors(context);
    final levels = {..._levels, if (!_levels.containsKey(widget.priority)) widget.priority: '${widget.priority}'};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 14,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('任务优先级', style: colors.itemMetadataStyle),
            IgnorePointer(
              ignoring: _busy,
              child: CupertinoSlidingSegmentedControl<int>(
                groupValue: widget.priority,
                children: {
                  for (final item in levels.entries)
                    item.key: Text(item.value, style: TextStyle(color: colors.label, fontSize: 13)),
                },
                onValueChanged: _set,
              ),
            ),
          ],
        ),
        if (_error != null) Text(_error!, style: colors.editorCaption(error: true)),
      ],
    );
  }
}
