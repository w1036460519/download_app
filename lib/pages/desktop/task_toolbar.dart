import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../diagnostics/render_diagnostics.dart';
import '../../utils/app_colors.dart';
import 'add_link_dialog.dart';
import 'add_file_dialog.dart';

class DesktopTaskToolbar extends StatelessWidget {
  const DesktopTaskToolbar({
    super.key,
    required this.controller,
    required this.onSearch,
    required this.onPause,
    required this.onResume,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSearch;
  final VoidCallback? onPause;
  final VoidCallback? onResume;

  static const _height = 32.0;
  static const _shape = LiquidRoundedRectangle(borderRadius: 8);

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    Widget action(IconData icon, String label, VoidCallback? onTap, {bool primary = false}) {
      final color = primary ? colors.onFilledAction : colors.label;
      return GlassButton.custom(
        shape: _shape,
        height: _height,
        width: primary ? 112 : 94,
        style: primary ? GlassButtonStyle.prominent : GlassButtonStyle.clear,
        enabled: onTap != null,
        onTap: onTap ?? () {},
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            Icon(icon, size: 14, color: color),
            Text(label, style: TextStyle(fontSize: 13, color: color)),
            if (primary) Icon(CupertinoIcons.chevron_down, size: 11, color: color),
          ],
        ),
      );
    }

    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        action(CupertinoIcons.pause_fill, '全部暂停', onPause),
        action(CupertinoIcons.play_fill, '全部开始', onResume),
        GlassPopover(
          onOpen: () => RenderDiagnostics.mark('menu.add'),
          popoverWidth: 160,
          popoverBorderRadius: 10,
          triggerBuilder: (_, toggle) => action(CupertinoIcons.add, '添加任务', toggle, primary: true),
          contentBuilder: (_, close) => Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (icon, title, open) in [
                  (CupertinoIcons.link, '添加链接', DesktopLinkDialog.show),
                  if (!kIsWeb) (CupertinoIcons.doc, '添加文件', DesktopFileDialog.show),
                ])
                  GlassMenuItem(
                    title: title,
                    icon: Icon(icon),
                    iconSize: 16,
                    height: 34,
                    titleStyle: const TextStyle(fontSize: 13),
                    onTap: () {
                      close();
                      RenderDiagnostics.mark(icon == CupertinoIcons.link ? 'dialog.link' : 'dialog.file');
                      open(context);
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final stack = box.maxWidth < 470;
        final header = Row(
          spacing: 10,
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: desktopSearchField(colors, controller, onSearch, '搜索任务'),
                ),
              ),
            ),
            if (!stack) actions,
          ],
        );
        return stack
            ? Column(crossAxisAlignment: CrossAxisAlignment.end, spacing: 8, children: [header, actions])
            : header;
      },
    );
  }
}

Widget desktopSearchField(
  AppColors colors,
  TextEditingController controller,
  ValueChanged<String> onSearch,
  String placeholder,
) => GlassTextField.search(
  shape: const LiquidRoundedRectangle(borderRadius: 8),
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
  prefixIcon: Icon(CupertinoIcons.search, size: 16, color: colors.secondary),
  suffixIcon: controller.text.isEmpty
      ? null
      : SizedBox.square(
          dimension: 22,
          child: Icon(CupertinoIcons.clear_circled_solid, size: 16, color: colors.secondary),
        ),
  suffixSemanticLabel: '清空搜索',
  onSuffixTap: () {
    controller.clear();
    onSearch('');
  },
  controller: controller,
  height: 32,
  placeholder: placeholder,
  onChanged: onSearch,
  textStyle: TextStyle(fontSize: 13, color: colors.label),
  placeholderStyle: TextStyle(fontSize: 13, color: colors.secondary),
);
