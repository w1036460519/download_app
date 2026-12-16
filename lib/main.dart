import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry, kDebugMode, kProfileMode, kReleaseMode;
import 'package:flutter/services.dart' show SystemUiOverlayStyle, rootBundle;
// ignore: deprecated_member_use
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalMaterialLocalizations;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'components/app_splash.dart';
import 'engine/download_task_handler.dart';
import 'engine/engine_config.dart';
import 'log_manager.dart';
import 'network_manager.dart';
import 'pages/home_page.dart';
import 'settings_manager.dart';
import 'utils/app_colors.dart';
import 'utils/responsive_layout.dart';

void main() {
  final startupClock = Stopwatch()..start();
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Animated Noto Emoji'], await rootBundle.loadString('assets/zodiac/CREDITS.txt'));
  });
  // 使用各组件的默认画质，不根据帧耗时动态降级。
  runApp(LiquidGlassWidgets.wrap(child: MyApp(startupClock: startupClock)));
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
  late Future<void> _ready;
  late Completer<void> _splashEnd;

  Future<void> _prewarmGlass() async {
    try {
      await LiquidGlassWidgets.initialize();
    } catch (error) {
      // 预热失败时保留 1.30 的首次挂载懒加载路径。
      debugPrint('[Glass] 预热失败：$error');
    }
  }

  void _releaseStartup() {
    if (!_splashEnd.isCompleted) _splashEnd.complete();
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
      onExitRequested: () async {
        if (!_exiting) {
          _exiting = true;
          _releaseStartup();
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
    _releaseStartup();
    _lifecycleListener.dispose();
    super.dispose();
  }

  void _shutdown() {
    NetworkManager.instance.destroy();
    DownloadTaskHandler.instance.destroy();
  }

  Future<void> _bootstrap({Stopwatch? startupClock}) async {
    _splashEnd = Completer<void>();
    final clock = startupClock ?? (Stopwatch()..start());
    try {
      await _initialize(clock, retry: startupClock == null);
    } catch (error, stackTrace) {
      _shutdown();
      debugPrint('下载器初始化失败：$error\n$stackTrace');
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

    // 在启动原生调度器前取得网络策略，避免恢复任务时抢先使用蜂窝网络。
    try {
      await NetworkManager.instance.initialize();
    } catch (e) {
      LogManager.instance.e('[NETWORK] 网络管理器初始化失败，降级为默认放行：$e');
    }
    if (!mounted || _exiting) return;

    // 原生 ABI 同步返回。先提交末帧，避免动态库加载、init 和 list_tasks 打断动画。
    final waitStart = clock.elapsedMilliseconds;
    await _splashEnd.future;
    if (!mounted || _exiting) return;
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
    final mode = kDebugMode ? 'debug' : (kProfileMode ? 'profile' : 'release');
    final summary =
        '[STARTUP] mode=$mode retry=$retry readyMs=$readyMs '
        'firstFrameMs=${frameMs ?? "pending"} splashWaitMs=${readyMs - (frameMs ?? readyMs)} '
        'bootstrapMs=${readyMs - startMs - (ffiStartMs - waitStart)} animationWaitMs=${ffiStartMs - waitStart} '
        'ffiMs=${ffiEndMs - ffiStartMs} '
        'rustInitMs=${rustEndMs - rustStartMs} loadTasksMs=${readyMs - rustEndMs}';
    LogManager.instance.i(summary);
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
        return ScreenTypeProvider(
          child: CupertinoApp(
            title: '轻取',
            debugShowCheckedModeBanner: false,
            localizationsDelegates: const [
              GlobalCupertinoLocalizations.delegate,
              // 视频进度条仍使用支持缓存区间的 Material Slider。
              // ignore: deprecated_member_use
              GlobalMaterialLocalizations.delegate,
            ],
            supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
            theme: CupertinoThemeData(brightness: brightness, primaryColor: AppColors.primary),
            // 只有移动端导航栏需要跨路由固定和空间不足时的操作折叠。
            // ignore: deprecated_member_use
            builder: (context, child) => CupertinoUiCompatibilityBridge(
              // Glass 固定按钮绘制在 Navigator 上方，开屏要覆盖整个导航层。
              child: FutureBuilder<void>(
                future: _ready,
                builder: (context, snapshot) {
                  // 业务就绪后由 AppSplash 在动画结束时挂载导航树。
                  final done = snapshot.connectionState == ConnectionState.done;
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
                    key: ObjectKey(_ready),
                    isDesktop: isDesktop,
                    ready: done,
                    onSettled: _releaseStartup,
                    page: done && snapshot.hasError
                        ? CupertinoPageScaffold(
                            child: Center(
                              child: CupertinoButton(
                                onPressed: () {
                                  final ready = _bootstrap();
                                  setState(() => _ready = ready);
                                },
                                child: const Text('下载器初始化失败，点击重试'),
                              ),
                            ),
                          )
                        : home,
                  );
                },
              ),
            ),
            home: const HomePage(),
          ),
        );
      },
    );
  }
}
