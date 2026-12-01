import 'dart:ui' show AppExitResponse;

import 'package:cupertino_ui/cupertino_ui.dart';
// ignore: deprecated_member_use
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalMaterialLocalizations;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'engine/download_task_handler.dart';
import 'engine/engine_config.dart';
import 'log_manager.dart';
import 'network_manager.dart';
import 'pages/home_page.dart';
import 'settings_manager.dart';
import 'utils/app_colors.dart';
import 'utils/responsive_layout.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LiquidGlassWidgets.initialize();
  runApp(
    LiquidGlassWidgets.wrap(
      adaptiveConfig: const GlassAdaptiveScopeConfig(
        minQuality: GlassQuality.standard,
        maxQuality: GlassQuality.premium,
      ),
      adaptiveQuality: true,
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final AppLifecycleListener _lifecycleListener;
  bool _exiting = false;
  late Future<void> _ready;

  // ============================================================
  // 应用生命周期
  // 仅传递 brightness，颜色由各页面的配色定义 直接控制
  // ============================================================

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onExitRequested: () async {
        if (!_exiting) {
          _exiting = true;
          DownloadTaskHandler.instance.destroy();
          LogManager.instance.i('[EXIT] 应用退出，引擎已销毁');
        }
        return AppExitResponse.exit;
      },
    );
    _ready = _bootstrap();
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    try {
      await _initialize();
    } catch (error, stackTrace) {
      debugPrint('下载器初始化失败：$error\n$stackTrace');
      rethrow;
    }
  }

  Future<void> _initialize() async {
    // 初始化日志管理器
    final support = await SettingsManager.instance.resolveApplicationSupport();
    await LogManager.instance.initialize(supportDirectory: support);

    // 初始化设置管理器
    await SettingsManager.instance.initialize();

    // 初始化引擎配置（加载持久化设置 + 获取工作目录）
    await EngineConfig.instance.initialize();
    if (!mounted || _exiting) return;

    // 初始化统一任务处理器（FFI 库加载），必须在 apply 之前确保函数指针就绪
    DownloadTaskHandler.instance.initialize();

    // 首次下发配置到 wrapper
    if (EngineConfig.instance.apply() != 0) throw StateError('下载器初始化失败');
    await SettingsManager.instance.commitDownloadLocations();
    await DownloadTaskHandler.instance.loadTasks();
    if (!mounted || _exiting) return;

    // 初始化网络管理器（监听网络变更，控制下载闸门）。
    // 失败不阻断启动：原生闸门默认放行，仅失去网络切换时的自动管控。
    try {
      await NetworkManager.instance.initialize();
    } catch (e) {
      LogManager.instance.e('[NETWORK] 网络管理器初始化失败，降级为默认放行：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsManager.instance,
      builder: (context, child) {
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
              // Chewie 的 Material 菜单通过 Navigator 打开独立路由。
              // ignore: deprecated_member_use
              GlobalMaterialLocalizations.delegate,
            ],
            supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
            theme: CupertinoThemeData(brightness: brightness, primaryColor: AppColors.primary),
            // liquid_glass_widgets 仍从 Flutter SDK 读取 Cupertino 主题和本地化。
            // ignore: deprecated_member_use
            builder: (context, child) => CupertinoUiCompatibilityBridge(child: child!),
            home: FutureBuilder<void>(
              future: _ready,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return CupertinoPageScaffold(
                    child: Center(
                      child: CupertinoButton(
                        onPressed: () {
                          final ready = _bootstrap();
                          setState(() {
                            _ready = ready;
                          });
                        },
                        child: const Text('下载器初始化失败，点击重试'),
                      ),
                    ),
                  );
                }
                if (snapshot.connectionState != ConnectionState.done) {
                  return const CupertinoPageScaffold(child: Center(child: CupertinoActivityIndicator()));
                }
                return const HomePage();
              },
            ),
          ),
        );
      },
    );
  }
}
