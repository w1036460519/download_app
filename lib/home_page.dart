import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;

import 'download_compact_page.dart';
import 'components/add_task_dialog.dart';
import 'components/add_task_popup.dart';
import 'settings_page.dart';
import 'components/download_colors.dart';

/// 主导航：中间的添加按钮是操作入口，不参与页面切换。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _index = 0;
  bool _selectMode = false;
  late final Map<int, Widget> _pages = {
    0: DownloadCompactPage(
      onSelectModeChanged: (value) {
        if (_selectMode != value) setState(() => _selectMode = value);
      },
    ),
  };

  Widget _page(int index) => _pages.putIfAbsent(
    index,
    () => switch (index) {
      1 => _placeholder('文件', CupertinoIcons.folder, '暂无文件'),
      3 => _placeholder('播放', CupertinoIcons.play_rectangle, '暂无播放内容'),
      _ => const SettingsPage(embedded: true),
    },
  );

  Widget _placeholder(String title, IconData icon, String message) => CupertinoPageScaffold(
    navigationBar: CupertinoNavigationBar(middle: Text(title)),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: CupertinoColors.tertiaryLabel.resolveFrom(context)),
          const SizedBox(height: 12),
          Text(message, style: TextStyle(fontSize: 15, color: CupertinoColors.secondaryLabel.resolveFrom(context))),
        ],
      ),
    ),
  );

  Future<void> _add() async {
    final bool? added = await switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => AddTaskDialog.show(context),
      _ => AddTaskPopup.show(context),
    };
    if (added == true && mounted) setState(() => _index = 0);
  }

  Widget _tab(int index, IconData icon, IconData selectedIcon, String label) {
    final selected = _index == index;
    final color = selected
        ? CupertinoTheme.of(context).primaryColor
        : CupertinoColors.secondaryLabel.resolveFrom(context);
    return Expanded(
      child: Semantics(
        selected: selected,
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(vertical: 4),
          minimumSize: const Size(44, 48),
          onPressed: () => setState(() => _index = index),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(selected ? selectedIcon : icon, size: 24, color: color),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(fontSize: 11, fontWeight: selected ? FontWeight.w600 : FontWeight.w400, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _page(_index);
    return Column(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              for (final entry in _pages.entries)
                Offstage(
                  offstage: entry.key != _index,
                  child: HeroMode(
                    enabled: entry.key == _index,
                    child: TickerMode(enabled: entry.key == _index, child: entry.value),
                  ),
                ),
            ],
          ),
        ),
        if (!_selectMode)
          Container(
            padding: const EdgeInsets.only(top: 11, bottom: 22),
            decoration: BoxDecoration(
              color: (_index == 0 || _index == 4)
                  ? DownloadColors(context).panel
                  : CupertinoColors.systemBackground.resolveFrom(context),
              border: Border(top: BorderSide(color: CupertinoColors.separator.resolveFrom(context), width: 0.5)),
            ),
            child: SafeArea(
              top: false,
              bottom: false,
              child: Row(
                children: [
                  _tab(0, CupertinoIcons.square_list, CupertinoIcons.square_list_fill, '任务'),
                  _tab(1, CupertinoIcons.folder, CupertinoIcons.folder_fill, '文件'),
                  Expanded(
                    child: Center(
                      child: CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(48, 48),
                        onPressed: _add,
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: CupertinoTheme.of(context).primaryColor,
                          ),
                          child: const Icon(
                            CupertinoIcons.add,
                            size: 28,
                            color: CupertinoColors.white,
                            semanticLabel: '添加下载',
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Center(
                        child: Icon(CupertinoIcons.play_rectangle, size: 24, color: DownloadColors(context).disabled),
                      ),
                    ),
                  ),
                  _tab(4, CupertinoIcons.settings, CupertinoIcons.settings_solid, '设置'),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
