import 'package:cupertino_ui/cupertino_ui.dart';

import '../utils/app_colors.dart';
import 'splash_artwork.dart';

/// 动画末帧提交且业务就绪后才挂载首页，随后淡出遮罩。
class AppSplash extends StatefulWidget {
  const AppSplash({super.key, required this.isDesktop, required this.ready, required this.page});

  final bool isDesktop;
  final bool ready;
  final Widget page;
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
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 进入静止状态后，即使再关闭“减少动态效果”也不重播。
    if (MediaQuery.disableAnimationsOf(context) && _phase != _SplashPhase.dismissed) {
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

/// 启动失败时还没有挂载首页的 Navigator，重试直接交给应用入口。
class StartupFailure extends StatelessWidget {
  const StartupFailure({super.key, this.kernelError, required this.proxyError, required this.onRetry});

  final String? kernelError;

  final String? proxyError;
  final void Function({required bool disableProxy}) onRetry;

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    child: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (kernelError case final message?) ...[
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 12),
              ],
              if (proxyError case final message?) ...[
                const Text('代理设置无效，下载器未启动', textAlign: TextAlign.center),
                const SizedBox(height: 6),
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                CupertinoButton(onPressed: () => onRetry(disableProxy: true), child: const Text('关闭代理并重试')),
              ],
              CupertinoButton(
                onPressed: () => onRetry(disableProxy: false),
                child: Text(proxyError == null ? '下载器初始化失败，点击重试' : '保留代理并重试'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
