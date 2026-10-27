import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/material.dart';

import '../settings_manager.dart';
import '../utils/nickname_util.dart';
import '../utils/responsive_layout.dart';
import 'animations.dart';

/// 侧栏导航项元数据
typedef SidebarNavItem = ({
  dynamic section, // _NavSection 枚举，使用 dynamic 避免循环依赖
  IconData icon,
  IconData selectedIcon,
  String label,
  int badge,
  Widget content,
  bool visible,
});

/// 自适应侧栏组件
///
/// 根据 [ScreenType] 自动切换两档布局：
/// - medium（72pt）：紧凑档，仅图标 + 文字标签，纵向排列
/// - expanded（256pt）：展开档，图标 + 文字，整行胶囊高亮
///
/// 头部包含头像 + 昵称，展开档显示大头像与昵称，紧凑档仅小头像。
class AppSidebar extends StatelessWidget {
  const AppSidebar({super.key, required this.currentIndex, required this.onTap, required this.items});

  /// 当前选中的导航索引
  final int currentIndex;

  /// 导航项点击回调
  final ValueChanged<int> onTap;

  /// 导航项列表（图标、标签、徽标）
  final List<SidebarNavItem> items;

  @override
  Widget build(BuildContext context) {
    final highlightColor = CupertinoColors.activeBlue.resolveFrom(context);
    final screenType = ScreenTypeProvider.of(context);
    final extended = screenType == ScreenType.expanded;
    final sidebarWidth = extended ? 256.0 : 80.0;

    return SizedBox(
      width: sidebarWidth,
      child: Column(
        children: [
          _buildHeader(context, extended),
          const SizedBox(height: 8),
          ...items.asMap().entries.map((entry) {
            final i = entry.key;
            final item = entry.value;
            final isSelected = item.section.index == currentIndex;
            return GestureDetector(
              onTap: () => onTap(item.section.index),
              child: Container(
                width: sidebarWidth,
                margin: EdgeInsets.symmetric(horizontal: extended ? 12 : 8, vertical: 2),
                padding: EdgeInsets.symmetric(horizontal: extended ? 12 : 0, vertical: 12),
                decoration: BoxDecoration(
                  color: isSelected ? highlightColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(extended ? 12 : 8),
                ),
                child: extended
                    ? Row(
                        children: [
                          Icon(isSelected ? item.selectedIcon : item.icon, color: isSelected ? Colors.white : null),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              item.badge > 0 ? '${item.label}  ${item.badge}' : item.label,
                              style: TextStyle(color: isSelected ? Colors.white : null),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(isSelected ? item.selectedIcon : item.icon, color: isSelected ? Colors.white : null),
                          const SizedBox(height: 4),
                          Text(item.label, style: TextStyle(color: isSelected ? Colors.white : null)),
                        ],
                      ),
              ),
            );
          }),
        ],
      ),
    );
  }

  /// 侧栏头部：头像 + 昵称（macOS 顶部留白避让窗口按钮）
  ///
  /// 展开档大头像 + 昵称；紧凑档仅小头像。
  static Widget _buildHeader(BuildContext context, bool extended) {
    final theme = Theme.of(context);
    final nickname = SettingsManager.instance.nickname;
    final radius = extended ? 32.0 : 20.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(8, Platform.isMacOS ? 40 : 16, 8, 8),
      child: Column(
        children: [
          FadeSlideIn(
            offset: 12,
            child: BounceIn(
              child: CircleAvatar(
                radius: radius,
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Text(avatarEmojiForNickname(nickname), style: TextStyle(fontSize: radius)),
              ),
            ),
          ),
          if (extended)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                nickname,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }
}
