import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../download_compact_page.dart';
import '../file_compact_page.dart';
import '../settings_page.dart';

class HomeCompactPage extends StatefulWidget {
  const HomeCompactPage({super.key});

  @override
  State<HomeCompactPage> createState() => _HomeCompactPageState();
}

class _HomeCompactPageState extends State<HomeCompactPage> {
  int _index = 0;
  final _isBottomBarHidden = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _isBottomBarHidden.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    return ValueListenableBuilder<bool>(
      valueListenable: _isBottomBarHidden,
      builder: (context, hiddenForSelection, _) {
        final tabBar = GlassTabBar.bottom(
          selectedIndex: _index,
          onTabSelected: (index) => setState(() => _index = index),
          // verticalPadding: 8,
          tabs: const [
            GlassTab(icon: Icon(CupertinoIcons.arrow_down_circle), label: '任务'),
            GlassTab(icon: Icon(CupertinoIcons.folder), label: '文件'),
            GlassTab(icon: Icon(CupertinoIcons.gear), label: '设置'),
          ],
        );
        final bottomBar = hiddenForSelection || keyboardVisible ? null : tabBar;
        return switch (_index) {
          0 => DownloadCompactPage(bottomBar: tabBar),
          1 => FileCompactPage(
            onSelectModeChanged: (selecting) => _isBottomBarHidden.value = selecting,
            bottomBar: bottomBar,
            bottomBarHeight: tabBar.preferredSize.height,
          ),
          2 => SettingsPage(bottomBar: bottomBar),
          _ => throw RangeError.range(_index, 0, 2),
        };
      },
    );
  }
}
