import 'package:material_ui/material_ui.dart';

/// iOS 风格动画组件封装
///
/// 提供常用的动画效果：
/// - FadeSlideIn：淡入 + 滑入（列表项入场）
/// - PulseAnimation：脉冲动画（下载中图标）
/// - SpringScale：弹簧缩放（按钮点击）
/// - AnimatedProgress：平滑进度条过渡
/// - Shimmer：骨架屏闪烁
/// - BounceIn：弹跳入场（空状态图标）

// ========== FadeSlideIn ==========

/// 淡入 + 滑入动画，适用于列表项入场
class FadeSlideIn extends StatefulWidget {
  final Widget child;

  /// 动画延迟（毫秒）
  final int delayMs;

  /// 滑入起始偏移
  final double offset;

  /// 动画时长
  final Duration duration;

  /// 曲线
  final Curve curve;

  const FadeSlideIn({
    super.key,
    required this.child,
    this.delayMs = 0,
    this.offset = 20,
    this.duration = const Duration(milliseconds: 350),
    this.curve = Curves.easeOutCubic,
  });

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _fadeAnimation = CurvedAnimation(parent: _controller, curve: widget.curve);
    _slideAnimation = Tween<Offset>(
      begin: Offset(0, widget.offset / 100),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: widget.curve));

    if (widget.delayMs > 0) {
      Future.delayed(Duration(milliseconds: widget.delayMs), () {
        if (mounted) _controller.forward();
      });
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: SlideTransition(position: _slideAnimation, child: widget.child),
    );
  }
}

// ========== PulseAnimation ==========

/// 脉冲动画，适用于下载中的状态图标
class PulseAnimation extends StatefulWidget {
  final Widget child;

  /// 是否激活脉冲
  final bool isActive;

  /// 脉冲最小缩放
  final double minScale;

  /// 脉冲最大缩放
  final double maxScale;

  /// 单次脉冲时长
  final Duration duration;

  const PulseAnimation({
    super.key,
    required this.child,
    this.isActive = true,
    this.minScale = 0.92,
    this.maxScale = 1.08,
    this.duration = const Duration(milliseconds: 800),
  });

  @override
  State<PulseAnimation> createState() => _PulseAnimationState();
}

class _PulseAnimationState extends State<PulseAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _scaleAnimation = Tween<double>(
      begin: widget.minScale,
      end: widget.maxScale,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

    if (widget.isActive) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(PulseAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.isActive && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(scale: _scaleAnimation, child: widget.child);
  }
}

// ========== SpringScale ==========

/// 弹簧缩放动画，适用于按钮点击反馈
class SpringScale extends StatefulWidget {
  final Widget child;

  /// 点击回调
  final VoidCallback? onTap;

  /// 按下时缩放
  final double pressedScale;

  /// 弹簧曲线
  final Curve curve;

  /// 动画时长
  final Duration duration;

  const SpringScale({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.92,
    this.curve = Curves.easeOutCubic,
    this.duration = const Duration(milliseconds: 150),
  });

  @override
  State<SpringScale> createState() => _SpringScaleState();
}

class _SpringScaleState extends State<SpringScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _scaleAnimation = Tween<double>(
      begin: 1.0,
      end: widget.pressedScale,
    ).animate(CurvedAnimation(parent: _controller, curve: widget.curve));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails _) {
    if (!_isPressed) {
      _isPressed = true;
      _controller.forward();
    }
  }

  void _onTapUp(TapUpDetails _) {
    if (_isPressed) {
      _isPressed = false;
      _controller.reverse();
    }
    widget.onTap?.call();
  }

  void _onTapCancel() {
    if (_isPressed) {
      _isPressed = false;
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: _onTapDown,
      onTapUp: _onTapUp,
      onTapCancel: _onTapCancel,
      behavior: HitTestBehavior.opaque,
      child: ScaleTransition(scale: _scaleAnimation, child: widget.child),
    );
  }
}

// ========== AnimatedProgress ==========

/// 平滑进度条过渡动画
class AnimatedProgress extends StatelessWidget {
  final double value;
  final Color backgroundColor;
  final Color valueColor;
  final double height;
  final Duration duration;
  final Curve curve;

  const AnimatedProgress({
    super.key,
    required this.value,
    required this.backgroundColor,
    required this.valueColor,
    this.height = 5,
    this.duration = const Duration(milliseconds: 400),
    this.curve = Curves.easeOutCubic,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            ColoredBox(color: backgroundColor),
            AnimatedFractionallySizedBox(
              duration: duration,
              curve: curve,
              widthFactor: value.clamp(0.0, 1.0),
              child: ColoredBox(color: valueColor),
            ),
          ],
        ),
      ),
    );
  }
}

// ========== Shimmer ==========

/// 骨架屏闪烁动画
class Shimmer extends StatefulWidget {
  final Widget child;

  /// 是否显示闪烁
  final bool isActive;

  /// 闪烁颜色
  final Color? shimmerColor;

  /// 单次闪烁时长
  final Duration duration;

  const Shimmer({
    super.key,
    required this.child,
    this.isActive = true,
    this.shimmerColor,
    this.duration = const Duration(milliseconds: 1500),
  });

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _animation = Tween<double>(begin: -1.0, end: 2.0).animate(_controller);
    if (widget.isActive) _controller.repeat();
  }

  @override
  void didUpdateWidget(Shimmer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.isActive && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isActive) return widget.child;

    final baseColor =
        widget.shimmerColor ??
        Theme.of(context).colorScheme.surfaceContainerHighest;

    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        return ShaderMask(
          shaderCallback: (bounds) {
            return LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                baseColor.withValues(alpha: 0.3),
                baseColor.withValues(alpha: 0.8),
                baseColor.withValues(alpha: 0.3),
              ],
              stops: [
                (_animation.value - 0.3).clamp(0.0, 1.0),
                _animation.value.clamp(0.0, 1.0),
                (_animation.value + 0.3).clamp(0.0, 1.0),
              ],
            ).createShader(bounds);
          },
          blendMode: BlendMode.srcATop,
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

// ========== BounceIn ==========

/// 弹跳入场动画，适用于空状态图标
class BounceIn extends StatefulWidget {
  final Widget child;

  /// 动画时长
  final Duration duration;

  /// 弹跳幅度
  final double bounceFactor;

  const BounceIn({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 600),
    this.bounceFactor = 0.15,
  });

  @override
  State<BounceIn> createState() => _BounceInState();
}

class _BounceInState extends State<BounceIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);

    _scaleAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.0, end: 1.0 + widget.bounceFactor),
        weight: 60,
      ),
      TweenSequenceItem(
        tween: Tween<double>(
          begin: 1.0 + widget.bounceFactor,
          end: 1.0 - widget.bounceFactor * 0.5,
        ),
        weight: 20,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0 - widget.bounceFactor * 0.5, end: 1.0),
        weight: 20,
      ),
    ]).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));

    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.5, curve: Curves.easeOut),
    );

    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: ScaleTransition(scale: _scaleAnimation, child: widget.child),
    );
  }
}

// ========== SlideTransition Widget ==========

/// 滑入/滑出过渡，适用于面板切换
class SlidePanel extends StatelessWidget {
  final Widget child;
  final bool isVisible;
  final Duration duration;
  final Curve curve;
  final Axis direction;

  const SlidePanel({
    super.key,
    required this.child,
    this.isVisible = true,
    this.duration = const Duration(milliseconds: 300),
    this.curve = Curves.easeInOutCubic,
    this.direction = Axis.horizontal,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSlide(
      offset: isVisible
          ? Offset.zero
          : (direction == Axis.horizontal
                ? const Offset(1, 0)
                : const Offset(0, 1)),
      duration: duration,
      curve: curve,
      child: AnimatedOpacity(
        opacity: isVisible ? 1.0 : 0.0,
        duration: duration,
        curve: curve,
        child: child,
      ),
    );
  }
}

// ========== FadeScale ==========

/// 淡入 + 缩放动画，适用于弹窗/对话框内容
class FadeScale extends StatefulWidget {
  final Widget child;
  final Duration duration;
  final Curve curve;

  const FadeScale({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 250),
    this.curve = Curves.easeOutCubic,
  });

  @override
  State<FadeScale> createState() => _FadeScaleState();
}

class _FadeScaleState extends State<FadeScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _fadeAnimation = CurvedAnimation(parent: _controller, curve: widget.curve);
    _scaleAnimation = Tween<double>(
      begin: 0.85,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: widget.curve));
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: ScaleTransition(scale: _scaleAnimation, child: widget.child),
    );
  }
}
