import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../utils/app_colors.dart';
import 'name_tooltip.dart';

/// 取消返回 null，确认返回是否同时删除本地文件。
Future<bool?> confirmDesktopTaskDeletion(BuildContext context, int count, String firstName) {
  var deleteFiles = false;
  return showCupertinoDialog<bool>(
    context: context,
    builder: (context) {
      final c = AppColors(context);
      final navigator = Navigator.of(context);
      const shape = LiquidRoundedRectangle(borderRadius: 8);
      return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => navigator.pop()},
        child: Focus(
          autofocus: true,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Container(
                width: 360,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: c.panel,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: c.separator, width: .5),
                  boxShadow: const [BoxShadow(color: Color(0x30000000), blurRadius: 26, offset: Offset(0, 8))],
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    spacing: 10,
                    children: [
                      Text(
                        count == 1 ? '删除任务' : '删除 $count 项任务',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.label),
                      ),
                      if (count == 1 && firstName.isNotEmpty)
                        DesktopNameTooltip(
                          message: firstName,
                          child: Text(
                            firstName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: c.itemMetadataStyle.copyWith(fontSize: 13),
                          ),
                        ),
                      StatefulBuilder(
                        builder: (context, update) {
                          void select(bool value) => update(() => deleteFiles = value);
                          return MergeSemantics(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              excludeFromSemantics: true,
                              onTap: () => select(!deleteFiles),
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: 4,
                                  children: [
                                    SizedBox.square(
                                      dimension: 24,
                                      child: CupertinoCheckbox(
                                        value: deleteFiles,
                                        onChanged: (value) => select(value == true),
                                      ),
                                    ),
                                    Text(
                                      '同时删除文件',
                                      style: TextStyle(fontSize: 13, color: deleteFiles ? c.destructiveLabel : c.label),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        spacing: 8,
                        children: [
                          GlassButton.custom(
                            width: 72,
                            height: 30,
                            shape: shape,
                            style: GlassButtonStyle.clear,
                            onTap: () => navigator.pop(),
                            child: Text('取消', style: TextStyle(fontSize: 13, color: c.label)),
                          ),
                          GlassButton.custom(
                            width: 72,
                            height: 30,
                            shape: shape,
                            style: GlassButtonStyle.clear,
                            onTap: () => navigator.pop(deleteFiles),
                            child: Text(
                              '删除',
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.destructiveLabel),
                            ),
                          ),
                        ],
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
