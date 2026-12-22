import 'package:cupertino_ui/cupertino_ui.dart';

import '../engine/engine_config.dart';
import '../engine/models/task_snapshot.dart';
import '../task_status.dart';
import '../utils/app_colors.dart';

/// 暂停、倍率达标和全局禁用都会停止上传。只有单任务的手动停止可以在这里解除。
class TaskSharingControl extends StatelessWidget {
  const TaskSharingControl({super.key, required this.detail, required this.onChanged, this.desktop = false});

  final TaskSnapshot detail;
  final ValueChanged<bool>? onChanged;
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    if (detail.key.kernelId == null || (detail.key.keyType != kKeyTypeBt && detail.key.keyType != kKeyTypeEd2k)) {
      return const SizedBox.shrink();
    }
    final colors = AppColors(context);
    final engine = EngineConfig.instance;
    final stopped = detail.sharingStoppedByUser;
    final enabled =
        onChanged != null && detail.status != TaskStatus.deleting && detail.failureKind != 'recovery_blocked';
    final style = desktop
        ? colors.itemMetadataStyle.copyWith(fontSize: 13)
        : TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: colors.secondary);
    return Row(
      children: [
        SizedBox(
          width: desktop ? 76 : MediaQuery.textScalerOf(context).scale(84) + 8,
          child: Text('分享策略', style: style),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: engine,
            builder: (context, _) {
              final policy = !engine.seedingEnabled
                  ? '已关闭'
                  : engine.seedRatioLimit == 0
                  ? '不限倍率'
                  : '${engine.seedRatioLimit} 倍';
              final action = stopped
                  ? '恢复跟随全局'
                  : engine.seedingEnabled
                  ? '停止分享'
                  : '保持停止';
              return Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(stopped ? '手动停止' : '跟随全局（$policy）', style: style.copyWith(color: colors.label)),
                  CupertinoButton(
                    minimumSize: Size.square(desktop ? 26 : 44),
                    padding: EdgeInsets.zero,
                    onPressed: enabled ? () => onChanged!(!stopped) : null,
                    child: Text(action, style: style.copyWith(color: enabled ? colors.actionLabel : colors.disabled)),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
