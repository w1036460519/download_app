import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassButton, GlassButtonStyle, LiquidRoundedRectangle;

import '../../components/zodiac_avatar.dart';
import '../../diagnostics/render_diagnostics.dart';
import '../../download_compact_page.dart';
import '../../file_compact_page.dart';
import '../../settings_manager.dart';
import '../../utils/nickname_util.dart';
import '../../settings_page.dart';
import '../../utils/app_colors.dart';
import 'file_browser.dart';
import 'name_tooltip.dart';

class HomeDesktopPage extends StatefulWidget {
  const HomeDesktopPage({super.key});

  @override
  State<HomeDesktopPage> createState() => _HomeDesktopPageState();
}

class _HomeDesktopPageState extends State<HomeDesktopPage> {
  int index = 0;
  bool compact = false;

  @override
  void initState() {
    super.initState();
    RenderDiagnostics.mark('page.tasks');
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors(context);
    return CupertinoPageScaffold(
      backgroundColor: colors.panel,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: box.maxWidth.clamp(compact ? 576.0 : 680.0, double.infinity).toDouble(),
              child: Row(
                children: [
                  // 侧栏悬停与头像动画不应让右侧任务区一起重绘。
                  RepaintBoundary(
                    child: _Sidebar(
                      width: compact ? 64 : (box.maxWidth * .17).clamp(168.0, 220.0).toDouble(),
                      compact: compact,
                      selected: index,
                      toggle: () => setState(() => compact = !compact),
                      select: (i) {
                        RenderDiagnostics.mark(const ['page.tasks', 'page.files', 'page.settings'][i]);
                        setState(() => index = i);
                      },
                    ),
                  ),
                  Expanded(
                    child: switch (index) {
                      1 => kIsWeb ? const FileCompactPage() : const DesktopFileBrowser(),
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

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.width,
    required this.compact,
    required this.selected,
    required this.toggle,
    required this.select,
  });

  final double width;
  final bool compact;
  final int selected;
  final VoidCallback toggle;
  final ValueChanged<int> select;

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    Widget destination(int i, String label, IconData icon, IconData filled) => _SidebarButton(
      label: label,
      compact: compact,
      selected: selected == i,
      icon: selected == i ? filled : icon,
      onPressed: () => select(i),
    );

    final toggleButton = _SidebarButton(
      label: compact ? '展开边栏' : '收起边栏',
      icon: CupertinoIcons.sidebar_left,
      compact: true,
      onPressed: toggle,
    );
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: Color.lerp(c.panel, c.mutedSurface, .48),
        border: Border(right: BorderSide(color: c.separator, width: .5)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: CustomScrollView(
        primary: false,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: compact && !kIsWeb && Platform.isMacOS ? 36 : 6),
                Align(
                  alignment: compact ? Alignment.center : Alignment.centerRight,
                  child: SizedBox(width: compact ? 40 : 32, child: toggleButton),
                ),
                SizedBox(height: compact ? 8 : 2),
                Center(
                  child: _GuestProfile(compact: compact, pageIndex: selected),
                ),
                Container(
                  height: .5,
                  color: c.separator,
                  margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                ),
                destination(0, '任务', CupertinoIcons.arrow_down_circle, CupertinoIcons.arrow_down_circle_fill),
                const SizedBox(height: 4),
                destination(1, '文件', CupertinoIcons.folder, CupertinoIcons.folder_fill),
              ],
            ),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: .5,
                  color: c.separator,
                  margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                ),
                destination(2, '设置', CupertinoIcons.gear_alt, CupertinoIcons.gear_alt_fill),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GuestProfile extends StatelessWidget {
  const _GuestProfile({required this.compact, required this.pageIndex});

  final int pageIndex;

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final settings = SettingsManager.instance;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final nickname = settings.nickname.trim();
        final name = nickname.isEmpty ? '未登录' : nickname;
        final avatar = ZodiacAvatar(
          key: const ValueKey('guest-avatar'),
          animal: Zodiac.forName(name),
          pageIndex: pageIndex,
          size: compact ? 36 : 68,
        );
        if (compact) return DesktopNameTooltip.action(message: name, child: avatar);
        return Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 9,
          children: [
            avatar,
            DesktopNameTooltip(
              message: name,
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppColors(context).itemNameStyle.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SidebarButton extends StatefulWidget {
  const _SidebarButton({
    required this.label,
    required this.icon,
    required this.compact,
    required this.onPressed,
    this.selected,
  });
  final String label;
  final IconData icon;
  final bool compact;
  final bool? selected;
  final VoidCallback onPressed;

  @override
  State<_SidebarButton> createState() => _SidebarButtonState();
}

class _SidebarButtonState extends State<_SidebarButton> {
  bool hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final active = widget.selected == true;
    final foreground = active ? c.onFilledAction : c.label;
    final button = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() => hovered = false),
      child: AnimatedContainer(
        duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 120),
        decoration: BoxDecoration(
          color: !active && hovered ? c.label.withValues(alpha: .07) : CupertinoColors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: GlassButton.custom(
          label: widget.compact ? widget.label : '',
          isSelected: widget.selected,
          shape: const LiquidRoundedRectangle(borderRadius: 10),
          style: active ? GlassButtonStyle.prominent : GlassButtonStyle.transparent,
          interactionScale: 1,
          stretch: 0,
          onTap: widget.onPressed,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: widget.selected == null ? 40 : 44),
            child: Padding(
              padding: widget.compact ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisAlignment: widget.compact ? MainAxisAlignment.center : MainAxisAlignment.start,
                children: [
                  Icon(
                    widget.icon,
                    size: 20,
                    color: active
                        ? foreground
                        : hovered
                        ? c.label
                        : c.onMutedSurface,
                  ),
                  if (!widget.compact) ...[
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        widget.label,
                        style: c.itemNameStyle.copyWith(
                          fontSize: 15,
                          color: foreground,
                          fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return widget.compact ? DesktopNameTooltip.action(message: widget.label, child: button) : button;
  }
}
