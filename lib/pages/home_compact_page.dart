import 'package:cupertino_ui/cupertino_ui.dart';

import '../download_compact_page.dart';
import '../file_page.dart';
import '../settings_page.dart';

class HomeCompactPage extends StatefulWidget {
  const HomeCompactPage({super.key});

  @override
  State<StatefulWidget> createState() => _HomeCompactPageState();
}

class _HomeCompactPageState extends State<HomeCompactPage> {
  int _index = 0;
  final ValueNotifier<bool> _isBottomBarHidden = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _isBottomBarHidden.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bottom = media.viewPadding.bottom;
    final taskKeyboardVisible = _index == 0 && media.viewInsets.bottom > 0;

    return CupertinoPageScaffold(
      backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
      child: Column(
        children: [
          Expanded(
            child: SafeArea(
              top: false,
              bottom: false,
              child: switch (_index) {
                0 => DownloadCompactPage(isBottomBarHidden: _isBottomBarHidden),
                1 => FilePage(onSelectModeChanged: (selecting) => _isBottomBarHidden.value = selecting),
                2 => const SettingsPage(embedded: true),
                _ => throw RangeError.range(_index, 0, 2),
              },
            ),
          ),
          // 底部导航栏
          MediaQuery(
            data: media.copyWith(
              viewPadding: media.viewPadding.copyWith(bottom: (bottom - 10).clamp(0.0, bottom).toDouble()),
            ),
            child: ValueListenableBuilder<bool>(
              valueListenable: _isBottomBarHidden,
              // 向上滑入 向下滑出
              builder: (context, hiddenForSelection, child) {
                final hidden = hiddenForSelection || taskKeyboardVisible;
                return TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: hidden ? 0 : 1),
                  duration: media.disableAnimations ? Duration.zero : const Duration(milliseconds: 240),
                  curve: Curves.easeInOutCubic,
                  child: IgnorePointer(
                    ignoring: hidden,
                    child: ExcludeSemantics(excluding: hidden, child: child),
                  ),
                  builder: (context, heightFactor, child) => ClipRect(
                    child: Align(alignment: Alignment.topCenter, heightFactor: heightFactor, child: child),
                  ),
                );
              },
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: CupertinoTabBar(
                  border: const Border(),
                  currentIndex: _index,
                  onTap: (index) => setState(() => _index = index),
                  backgroundColor: CupertinoColors.systemBackground.resolveFrom(context),
                  inactiveColor: CupertinoColors.label.resolveFrom(context),
                  items: const [
                    BottomNavigationBarItem(
                      icon: Icon(CupertinoIcons.arrow_down_circle),
                      activeIcon: Icon(CupertinoIcons.arrow_down_circle_fill),
                      label: '任务',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(CupertinoIcons.folder),
                      activeIcon: Icon(CupertinoIcons.folder_fill),
                      label: '文件',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(CupertinoIcons.gear),
                      activeIcon: Icon(CupertinoIcons.gear_solid),
                      label: '设置',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
