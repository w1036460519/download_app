import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../download_compact_page.dart';
import '../../file_compact_page.dart';
import '../../settings_page.dart';
import '../../utils/app_colors.dart';

class HomeDesktopPage extends StatefulWidget {
  const HomeDesktopPage({super.key});

  @override
  State<HomeDesktopPage> createState() => _HomeDesktopPageState();
}

class _HomeDesktopPageState extends State<HomeDesktopPage> {
  int index = 0;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    const destinations = [
      (CupertinoIcons.arrow_down_circle, '任务'),
      (CupertinoIcons.folder, '文件'),
      (CupertinoIcons.gear, '设置'),
    ];
    return CupertinoPageScaffold(
      backgroundColor: colors.panel,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: box.maxWidth < 680 ? 680 : box.maxWidth,
              child: Row(
                children: [
                  Container(
                    width: (box.maxWidth * .17).clamp(168.0, 220.0).toDouble(),
                    color: colors.mutedSurface,
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(10, Platform.isMacOS ? 42 : 16, 10, 10),
                      children: [
                        for (final (i, item) in destinations.indexed)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Semantics(
                              selected: index == i,
                              child: CupertinoButton(
                                minimumSize: const Size.fromHeight(38),
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                color: index == i ? colors.selectedControl : null,
                                borderRadius: BorderRadius.circular(8),
                                onPressed: () => setState(() => index = i),
                                child: Row(
                                  spacing: 12,
                                  children: [
                                    Icon(item.$1, size: 19, color: index == i ? colors.action : colors.label),
                                    Text(
                                      item.$2,
                                      style: TextStyle(fontSize: 14, color: index == i ? colors.action : colors.label),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: switch (index) {
                      1 => const FileCompactPage(showRootTitle: false),
                      2 => const SettingsBody(),
                      _ => const DownloadCompactPage(desktop: true),
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
