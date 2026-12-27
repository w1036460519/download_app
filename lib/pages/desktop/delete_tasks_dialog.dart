import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../components/delete_tasks_dialog.dart';
import '../../utils/app_colors.dart';

/// 任务操作约定 null 表示取消，false 表示只删除任务、保留文件。
Future<bool?> confirmDesktopTaskDeletion(BuildContext context, int count) async {
  var deleteFiles = false;
  final confirmed = await _confirmDeletion(
    context,
    count,
    '删除任务',
    options: TaskDeletionOptions(onChanged: (value) => deleteFiles = value),
  );
  return confirmed == true ? deleteFiles : null;
}

Future<bool?> confirmDesktopFileDeletion(BuildContext context, int count, {required bool permanent}) =>
    _confirmDeletion(context, count, '删除文件', permanent: permanent);

Future<bool?> _confirmDeletion(
  BuildContext context,
  int count,
  String title, {
  bool permanent = false,
  Widget? options,
}) {
  return showCupertinoDialog<bool>(
    context: context,
    builder: (context) {
      final c = AppColors(context);
      final navigator = Navigator.of(context);
      const shape = LiquidRoundedRectangle(borderRadius: 8);
      Widget action(String label, {bool destructive = false}) => Expanded(
        child: GlassButton.custom(
          quality: GlassQuality.premium,
          height: 34,
          shape: shape,
          style: GlassButtonStyle.clear,
          onTap: () => navigator.pop(destructive ? true : null),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: destructive ? c.destructive : c.label,
                ),
              ),
            ),
          ),
        ),
      );

      return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => navigator.pop()},
        child: Focus(
          autofocus: true,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Container(
                width: 284,
                padding: const EdgeInsets.fromLTRB(18, 22, 18, 16),
                decoration: BoxDecoration(
                  color: c.panel,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: c.separator, width: .5),
                  boxShadow: const [BoxShadow(color: Color(0x30000000), blurRadius: 26, offset: Offset(0, 8))],
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,

                    children: [
                      Text(
                        title,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.label),
                      ),
                      ?options,
                      if (permanent) ...[
                        const SizedBox(height: 7),
                        Text(
                          '将永久删除，无法恢复',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: c.secondary),
                        ),
                      ],
                      const SizedBox(height: 20),
                      GlassBackdropGroup.hoisted(
                        backdrop: const SizedBox.shrink(),
                        overlay: Row(
                          spacing: 10,
                          children: [action('取消'), action(count == 1 ? '删除' : '删除 $count 项', destructive: true)],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
