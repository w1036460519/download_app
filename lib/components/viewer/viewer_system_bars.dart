import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 只有前台且位于栈顶的预览页能隐藏系统栏。
class ViewerSystemBars extends StatefulWidget {
  const ViewerSystemBars({super.key, required this.fullscreen, required this.child}) : _video = false;
  const ViewerSystemBars.video({super.key, required this.fullscreen, required this.child}) : _video = true;

  final bool _video;

  final bool fullscreen;
  final Widget child;

  @override
  State<ViewerSystemBars> createState() => _ViewerSystemBarsState();
}

class _ViewerSystemBarsState extends State<ViewerSystemBars> with WidgetsBindingObserver {
  static const _window = MethodChannel('leopard/player_window');
  // 系统栏属于整个窗口。旧页面的延迟重试也不能覆盖新页面的请求。
  static int _revision = 0;
  bool _current = false;
  bool _exiting = false;
  bool _hidden = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.isCurrentOf(context) ?? true;
    _sync();
  }

  @override
  void didUpdateWidget(ViewerSystemBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    final hide = widget.fullscreen && _foreground && _current && !_exiting;
    if (_hidden == hide) return;
    _hidden = hide;
    // 同一平台通道按发送顺序执行，退出时直接发送恢复，不等待前一次调用。
    unawaited(_apply(hide, ++_revision));
  }

  Future<void> _apply(bool hide, int revision, {bool retry = true}) async {
    try {
      final Future<void> operation;
      if (defaultTargetPlatform == TargetPlatform.android) {
        operation = _window.invokeMethod<void>(widget._video ? 'setStatusBarHidden' : 'setImageFullscreen', hide);
      } else if (widget._video && hide) {
        // 横屏视频仅隐藏顶部状态栏，保留底部手势提示。
        operation = SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: [SystemUiOverlay.bottom]);
      } else {
        operation = SystemChrome.setEnabledSystemUIMode(hide ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
      }
      await operation.timeout(const Duration(seconds: 2));
    } catch (error) {
      if (revision != _revision) return;
      debugPrint('[媒体预览] 系统栏切换失败 hidden=$hide: $error');
      if (!retry) return;
      // 隐藏失败也恢复，避免平台只执行了一半。恢复失败最多再试一次。
      if (!hide) await Future<void>.delayed(const Duration(milliseconds: 150));
      if (revision == _revision) await _apply(false, revision, retry: false);
    }
  }

  void _exit() {
    _exiting = true;
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _exit();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) _exit();
    },
    child: AnnotatedRegion<SystemUiOverlayStyle>(value: SystemUiOverlayStyle.light, child: widget.child),
  );
}
