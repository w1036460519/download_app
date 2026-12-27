import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry, kDebugMode, kProfileMode, kReleaseMode;
import 'package:flutter/services.dart' show SystemUiOverlayStyle, rootBundle;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'components/app_splash.dart';
import 'diagnostics/render_diagnostics.dart';
import 'download_space.dart';
import 'engine/download_task_handler.dart';
import 'engine/download_engine_binding.dart' show DownloadEngineBinding;
import 'engine/engine_config.dart';
import 'engine/kernel_compatibility.dart';
import 'log_manager.dart';
import 'network_manager.dart';
import 'pages/home_page.dart';
import 'settings_manager.dart';
import 'utils/app_colors.dart';

void main() {
  final startupClock = Stopwatch()..start();
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Animated Noto Emoji'], await rootBundle.loadString('assets/zodiac/CREDITS.txt'));
  });
  // 持续渲染压力下优先减弱滚动边缘模糊，再按需降低玻璃画质。
  runApp(LiquidGlassWidgets.wrap(adaptiveQuality: true, child: MyApp(startupClock: startupClock)));
}

class MyApp extends StatefulWidget {
  const MyApp({super.key, this.startupClock});

  final Stopwatch? startupClock;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final AppLifecycleListener _lifecycleListener;
  bool _exiting = false;
  bool _wasHidden = false;
  final _diagnostics = RenderDiagnostics();
  late Future<void> _ready;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_exiting) _diagnostics.start(View.of(context));
  }

  Future<void> _prewarmGlass() async {
    try {
      await LiquidGlassWidgets.initialize();
    } catch (error) {
      // 预热失败时保留 1.30 的首次挂载懒加载路径。
      debugPrint('[Glass] 预热失败 type=${error.runtimeType}');
    }
  }

  // ============================================================
  // 应用生命周期
  // 仅传递 brightness，颜色由各页面的配色定义 直接控制
  // ============================================================

  @override
  void initState() {
    super.initState();
    // 先提交开屏首帧。预热沿用各平台的自动策略，不阻塞业务初始化或首页。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _exiting) return;
      if (!kReleaseMode) {
        GlassPerformanceMonitor.configureForRefreshRate(View.of(context).display.refreshRate);
      }
      unawaited(_prewarmGlass());
    });
    _lifecycleListener = AppLifecycleListener(
      onHide: () => _wasHidden = true,
      onResume: () {
        if (_exiting) return;
        NetworkManager.instance.refresh();
        if (_wasHidden) {
          _wasHidden = false;
          DownloadEngineBinding.resumeTaskEvents();
        }
      },
      onExitRequested: () async {
        if (!_exiting) {
          _exiting = true;
          _diagnostics.stop();
          // 等待正在执行的原生调用返回，避免销毁后又启动调度器。
          try {
            await _ready;
          } catch (_) {
            // 失败时 _bootstrap 已清理本次启动的资源。
            return AppExitResponse.exit;
          }
          _shutdown();
          LogManager.instance.i('[EXIT] 应用退出，引擎已销毁');
        }
        return AppExitResponse.exit;
      },
    );
    _ready = _bootstrap(startupClock: widget.startupClock);
  }

  @override
  void dispose() {
    _diagnostics.stop();
    _lifecycleListener.dispose();
    super.dispose();
  }

  void _shutdown() {
    NetworkManager.instance.destroy();
    DownloadTaskHandler.instance.destroy();
  }

  Future<void> _bootstrap({Stopwatch? startupClock, bool disableProxy = false}) async {
    final clock = startupClock ?? (Stopwatch()..start());
    try {
      // 只有用户明确选择“关闭代理并重试”才更改已保存的设置。
      if (disableProxy) {
        await EngineConfig.instance.disableProxy();
        if (!mounted || _exiting) return;
      }
      await _initialize(clock, retry: startupClock == null);
    } catch (error) {
      _shutdown();
      debugPrint('[STARTUP] 初始化失败 elapsedMs=${clock.elapsedMilliseconds} type=${error.runtimeType}');
      rethrow;
    } finally {
      clock.stop();
    }
  }

  Future<void> _initialize(Stopwatch clock, {required bool retry}) async {
    final startMs = clock.elapsedMilliseconds;
    // 首帧提交与业务就绪分别计时，避免将开屏最短播放时长计入初始化。
    int? frameMs;
    WidgetsBinding.instance.addPostFrameCallback((_) => frameMs = clock.elapsedMilliseconds);

    await LogManager.instance.initialize();
    // 两组偏好共用 LocalStore，目录探测和播放记录恢复可独立执行。
    await Future.wait([SettingsManager.instance.initialize(), EngineConfig.instance.initialize()]);
    if (!mounted || _exiting) return;

    // 移动端在网络类型确认前保持离线，检测重试由网络管理器负责。
    await NetworkManager.instance.initialize();
    if (!mounted || _exiting) return;

    // 开屏只控制首页何时出现。网络策略就绪后立即启动引擎，原生启动在后台 isolate 运行。
    final ffiStartMs = clock.elapsedMilliseconds;
    DownloadTaskHandler.instance.initialize();
    final ffiEndMs = clock.elapsedMilliseconds;

    final rustStartMs = clock.elapsedMilliseconds;
    if (await EngineConfig.instance.apply() != 0) throw StateError('下载器初始化失败');
    final rustEndMs = clock.elapsedMilliseconds;
    if (!mounted || _exiting) return;
    await DownloadTaskHandler.instance.loadTasks();
    if (!mounted || _exiting) return;
    final readyMs = clock.elapsedMilliseconds;
    // 容量查询不影响首页显示，当次会话切换标签时直接复用结果。
    unawaited(DownloadSpace.refresh(SettingsManager.instance.effectiveDownloadPath));
    final mode = kDebugMode ? 'debug' : (kProfileMode ? 'profile' : 'release');
    final summary =
        '[STARTUP] 下载服务和任务列表已就绪 mode=$mode retry=$retry readyMs=$readyMs '
        'firstFrameMs=${frameMs ?? "pending"} bootstrapMs=${readyMs - startMs} '
        'ffiMs=${ffiEndMs - ffiStartMs} '
        'rustInitMs=${rustEndMs - rustStartMs} loadTasksMs=${readyMs - rustEndMs}';
    LogManager.instance.i(summary);
    _diagnostics.flush();
    unawaited(_diagnostics.logGraphicsAdapter());
    if (kProfileMode) debugPrint(summary);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsManager.instance,
      builder: (context, child) {
        final isDesktop = SettingsManager.instance.isDesktop;
        final brightness = switch (SettingsManager.instance.themeMode) {
          AppThemeMode.light => Brightness.light,
          AppThemeMode.dark => Brightness.dark,
          AppThemeMode.system => MediaQuery.platformBrightnessOf(context),
        };
        return CupertinoApp(
          title: '轻取',
          debugShowCheckedModeBanner: false,
          localizationsDelegates: const [GlobalCupertinoLocalizations.delegate],
          supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
          theme: CupertinoThemeData(brightness: brightness, primaryColor: AppColors.primary),
          // 只有移动端导航栏需要跨路由固定和空间不足时的操作折叠。
          // liquid_glass_widgets 仍使用 SDK 旧版 Cupertino，需同步主题和本地化。
          // ignore: deprecated_member_use
          builder: (context, child) => CupertinoUiCompatibilityBridge(
            // Glass 固定按钮绘制在 Navigator 上方，开屏要覆盖整个导航层。
            child: FutureBuilder<void>(
              future: _ready,
              builder: (context, snapshot) {
                // 先完成的一方等待另一方。初始化失败时也要等动画播放完，再显示重试入口。
                final done = snapshot.connectionState == ConnectionState.done;
                final attempt = _ready;
                final home = isDesktop
                    ? child!
                    : AnnotatedRegion<SystemUiOverlayStyle>(
                        // 看图等路由可覆盖状态栏。退出后即使下层页面未设置样式，也能跟随当前主题恢复。
                        value: SystemUiOverlayStyle(
                          statusBarBrightness: brightness,
                          statusBarIconBrightness: brightness == Brightness.dark ? Brightness.light : Brightness.dark,
                        ),
                        child: GlassNavigationShell(enableBackButtonHistoryMenu: false, child: child!),
                      );
                return AppSplash(
                  key: ObjectKey(attempt),
                  isDesktop: isDesktop,
                  ready: done,
                  page: done && snapshot.hasError
                      ? StartupFailure(
                          kernelError: snapshot.error is KernelCompatibilityError
                              ? (snapshot.error as KernelCompatibilityError).message
                              : null,
                          proxyError: snapshot.error is KernelCompatibilityError
                              ? null
                              : EngineConfig.instance.proxyError,
                          onRetry: ({required bool disableProxy}) {
                            // 快速连点时只有第一次点击能启动新的引擎。
                            if (_exiting || attempt != _ready) return;
                            final ready = _bootstrap(disableProxy: disableProxy);
                            setState(() => _ready = ready);
                          },
                        )
                      : home,
                );
              },
            ),
          ),
          home: const HomePage(),
        );
      },
    );
  }
}
