import 'package:cupertino_ui/cupertino_ui.dart';

import '../utils/app_colors.dart';
import 'splash_artwork.dart';

/// 动画末帧提交且业务就绪后才挂载首页，随后淡出遮罩。
class AppSplash extends StatefulWidget {
  const AppSplash({super.key, required this.isDesktop, required this.ready, required this.page, this.onSettled});

  final bool isDesktop;
  final bool ready;
  final Widget page;
  final VoidCallback? onSettled;
  static const duration = Duration(milliseconds: 1500);

  @override
  State<AppSplash> createState() => _AppSplashState();
}

enum _SplashPhase { logo, playing, settled, dismissed }

class _AppSplashState extends State<AppSplash> {
  _SplashPhase _phase = _SplashPhase.logo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _phase != _SplashPhase.logo) return;
      setState(() => _phase = _SplashPhase.playing);
    });
  }

  void _finishAnimation() {
    // onEnd 在帧构建前触发。先单独提交末帧，下一帧再承担首页布局和绘制。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _phase != _SplashPhase.playing) return;
      setState(() => _phase = _SplashPhase.settled);
      widget.onSettled?.call();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 关闭系统的“减少动态效果”后也不重新触发开屏。
    if (MediaQuery.disableAnimationsOf(context) && _phase != _SplashPhase.dismissed) {
      if (_phase != _SplashPhase.settled) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onSettled?.call();
        });
      }
      _phase = _SplashPhase.dismissed;
    }
  }

  @override
  Widget build(BuildContext context) {
    final interactive = widget.ready && _phase == _SplashPhase.dismissed;
    final canReveal = interactive || (widget.ready && _phase == _SplashPhase.settled);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (canReveal)
          IgnorePointer(
            ignoring: !interactive,
            child: ExcludeFocus(
              excluding: !interactive,
              child: ExcludeSemantics(excluding: !interactive, child: widget.page),
            ),
          ),
        if (!interactive)
          AnimatedOpacity(
            key: const ValueKey('splash-overlay'),
            opacity: canReveal ? 0 : 1,
            duration: const Duration(milliseconds: 180),
            onEnd: () => setState(() => _phase = _SplashPhase.dismissed),
            child: _buildSplash(context),
          ),
      ],
    );
  }

  Widget _buildSplash(BuildContext context) => CupertinoPageScaffold(
    key: const ValueKey('splash'),
    backgroundColor: AppColors(context).panel,
    child: Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: RepaintBoundary(
          child: switch (_phase) {
            _SplashPhase.logo => _artwork(0),
            _SplashPhase.playing => TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: AppSplash.duration,
              onEnd: _finishAnimation,
              builder: (context, t, _) => _artwork(t),
            ),
            _SplashPhase.settled || _SplashPhase.dismissed => _artwork(1),
          },
        ),
      ),
    ),
  );

  Widget _artwork(double t) => CustomPaint(
    key: const ValueKey('splash-logo'),
    size: Size.square(widget.isDesktop ? 384 : 320),
    painter: SplashArtwork(t, isDesktop: widget.isDesktop),
  );
}
