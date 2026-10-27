import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/download_compact_page.dart';
import 'package:flutter_localizations/flutter_localizations.dart' as flutter_localizations;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'components/common/colors.dart';
import 'components/common/sizes.dart';
import 'engine/download_task_handler.dart';
import 'engine/engine_config.dart';
import 'log_manager.dart';
import 'network_manager.dart';
import 'settings_manager.dart';
import 'utils/responsive_layout.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LiquidGlassWidgets.initialize();
  runApp(
    LiquidGlassWidgets.wrap(
      theme: GlassThemeData(
        light: GlassThemeVariant(glowColors: GlassGlowColors(primary: CupertinoColors.activeBlue)),
        dark: GlassThemeVariant(glowColors: GlassGlowColors(primary: CupertinoColors.activeBlue)),
      ),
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
  bool _initialized = false;
  late final AppLifecycleListener _lifecycleListener;

  // ============================================================
  // Material 3 主题配置
  // 仅传递 brightness，颜色由组件层 AppColors 直接控制
  // ============================================================

  @override
  void initState() {
    super.initState();
    // 监听应用生命周期，detached 时销毁 C++ 引擎避免退出崩溃
    _lifecycleListener = AppLifecycleListener(
      onDetach: () {
        DownloadTaskHandler.instance.destroy();
        LogManager.instance.i('[EXIT] 应用退出，引擎已销毁');
      },
    );
    // 首帧渲染完成后再初始化，避免阻塞 UI 显示
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bootstrap();
    });
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    // 初始化日志管理器
    await LogManager.instance.initialize();

    // 初始化设置管理器
    await SettingsManager.instance.initialize();

    // 初始化引擎配置（加载持久化设置 + 获取工作目录）
    await EngineConfig.instance.initialize();

    // 初始化统一任务处理器（FFI 库加载），必须在 apply 之前确保函数指针就绪
    DownloadTaskHandler.instance.initialize();

    // 首次下发配置到 wrapper
    EngineConfig.instance.apply();
    await DownloadTaskHandler.instance.loadTasks();

    // 初始化网络管理器（监听网络变更，控制下载闸门）。
    // 失败不阻断启动：原生闸门默认放行，仅失去网络切换时的自动管控。
    try {
      await NetworkManager.instance.initialize();
    } catch (e) {
      LogManager.instance.e('[NETWORK] 网络管理器初始化失败，降级为默认放行：$e');
    }

    if (mounted) {
      setState(() => _initialized = true);
    }
  }

  /// 构建指定亮度的 Cupertino 主题
  CupertinoThemeData _buildCupertinoTheme(Brightness brightness) {
    final screenType = ScreenBreakpoints.typeOf(MediaQuery.of(context).size.width);
    final baseTheme = CupertinoThemeData(
      brightness: brightness,
      primaryColor: AppColors.blue(brightness),
      barBackgroundColor: CupertinoColors.systemGroupedBackground.resolveFrom(context),
      applyThemeToAll: true,
    );
    final defaultTextTheme = baseTheme.textTheme;
    final textTheme = defaultTextTheme.copyWith(
      // 字体配置
      textStyle: defaultTextTheme.textStyle.copyWith(
        fontSize: AppSizes.body(screenType),
        color: AppColors.label(brightness),
        fontWeight: FontWeight.w500,
      ),
      actionTextStyle: defaultTextTheme.actionTextStyle.copyWith(fontSize: AppSizes.body(screenType)),
      actionSmallTextStyle: defaultTextTheme.actionSmallTextStyle.copyWith(fontSize: AppSizes.subheadline(screenType)),
      navTitleTextStyle: defaultTextTheme.navTitleTextStyle.copyWith(fontSize: AppSizes.body(screenType)),
      navLargeTitleTextStyle: defaultTextTheme.navLargeTitleTextStyle.copyWith(
        fontSize: AppSizes.largeTitle(screenType),
      ),
    );
    return baseTheme.copyWith(textTheme: textTheme);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsManager.instance,
      builder: (context, child) {
        // 根据设置解析当前亮度
        /*final brightness = switch (SettingsManager.instance.themeMode) {
          AppThemeMode.light => Brightness.light,
          AppThemeMode.dark => Brightness.dark,
          AppThemeMode.system => MediaQuery.platformBrightnessOf(context),
        };*/
        final brightness = MediaQuery.platformBrightnessOf(context);
        final cupertinoTheme = _buildCupertinoTheme(brightness);
        return ScreenTypeProvider(
          child: CupertinoApp(
            title: '下载管理',
            debugShowCheckedModeBanner: false,
            localizationsDelegates: const [
              flutter_localizations.GlobalCupertinoLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
            theme: cupertinoTheme,
            home: DownloadCompactPage(),
            /* home: Stack(
              children: [
                const DownloadManagerPage(),
                if (!_initialized)
                  Positioned.fill(
                    child: Container(
                      color: CupertinoColors.systemBackground.resolveFrom(context),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CupertinoActivityIndicator(radius: 14),
                            const SizedBox(height: 16),
                            Text(
                              '初始化中...',
                              style: TextStyle(
                                color: CupertinoColors.secondaryLabel.resolveFrom(context),
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),*/
          ),
        );
      },
    );
  }
}
