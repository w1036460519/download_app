import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../utils/app_colors.dart';

/// 遮罩覆盖整个应用，只有抽屉自身参与滑动，列表保留原有布局和滚动位置。
class DesktopDrawer extends StatelessWidget {
  const DesktopDrawer({super.key, required this.child});

  final Widget child;

  static Future<void> show(BuildContext context, {required WidgetBuilder builder, required String barrierLabel}) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: barrierLabel,
      barrierColor: const Color(0x26000000),
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (context, _, _) => DesktopDrawer(child: builder(context)),
      transitionBuilder: (context, animation, _, child) => Align(
        alignment: Alignment.centerRight,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop()},
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (_, constraints) => SizedBox(
            width: (constraints.maxWidth * .48).clamp(480.0, 720.0),
            height: double.infinity,
            child: ColoredBox(
              color: AppColors(context).surface,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: RepaintBoundary(child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
