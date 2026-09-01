import 'package:download_app/download_manager_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_player/super_player.dart';

import 'download_manager.dart';
import 'engine/http/http_task_handler.dart';
import 'engine/magnet/magnet_task_handler.dart';
import 'log_manager.dart';
import 'network_manager.dart';
import 'settings_manager.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 初始化日志管理器
  await LogManager.instance.initialize();

  // 初始化设置管理器
  await SettingsManager.instance.initialize();

  // 初始化下载管理器
  await DownloadManager.instance.initialize();

  // 注册任务处理器
  // 先注册 HTTP：其 initialize 触发 dw_init（库内 DB 打开 + 任务恢复），
  // 需早于 Magnet 注册 BT 进度回调，确保原生回调在库初始化后生效。
  DownloadManager.instance.registerHandler(HttpTaskHandler.instance);
  DownloadManager.instance.registerHandler(MagnetTaskHandler.instance);

  // 初始化处理器并加载任务
  await DownloadManager.instance.initializeHandlers();
  await DownloadManager.instance.loadTasks();

  // 初始化网络管理器（监听网络变更，控制下载闸门）。
  // 失败不阻断启动：原生闸门默认放行，仅失去网络切换时的自动管控。
  try {
    await NetworkManager.instance.initialize();
  } catch (e) {
    LogManager.instance.e('[NETWORK] 网络管理器初始化失败，降级为默认放行：$e');
  }

  // 初始化腾讯云播放器 License（仅 Android/iOS 生效）
  SuperPlayerPlugin.setGlobalLicense(
    'https://1256641259.trtcube-license.cn/license/v2/1256641259_1/v_cube.license',
    '84a367af3cfcb81eafc84faa5d9ea269',
  );

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // ============================================================
  // Material 3 主题配置
  // 原则：仅通过覆盖色槽（color role）把 Apple HIG 语义色贯通全局，
  // 不逐组件配置主题；所有引用这些色槽的组件自动适配。
  // M3 默认会按 HCT 色调表重定调种子色（亮色 primary 锁 tone 40 等），
  // 派生结果偏灰暗且不等于给定值，故对有 HIG 对应值的语义色显式覆盖：
  // 1. primary / error：直接取 HIG System Colors 规定值。
  // 2. secondaryContainer：M3 默认派生 #DFE0FF（几乎无彩度）导致导航选中态
  //    发灰。该色槽同时驱动 NavigationDrawer / NavigationBar / NavigationRail
  //    的选中指示器与 FilterChip / SegmentedButton 等选中态。
  // surface / outline / on* 等结构色继续由 M3 派生——HIG 无对应角色，
  // 且 M3 会据此保证对比度。
  // 色值来源：https://developer.apple.com/design/human-interface-guidelines/color
  // ============================================================

  /// 强调色：macOS systemBlue（亮色模式）
  static const Color _accentLight = Color(0xFF007AFF);

  /// 强调色：macOS systemBlue（暗色模式，亮度上提以适配深色背景）
  static const Color _accentDark = Color(0xFF0A84FF);

  /// 错误色：HIG systemRed（亮色模式）
  static const Color _errorLight = Color(0xFFFF383C);

  /// 错误色：HIG systemRed（暗色模式）
  static const Color _errorDark = Color(0xFFFF4245);

  /// 构建指定亮度的 Material 3 主题
  ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final accent = isDark ? _accentDark : _accentLight;
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: _accentLight,
        brightness: brightness,
        dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
        primary: accent,
        onPrimary: Colors.white,
        secondaryContainer: accent,
        onSecondaryContainer: Colors.white,
        error: isDark ? _errorDark : _errorLight,
        onError: Colors.white,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsManager.instance,
      builder: (context, child) {
        final settings = SettingsManager.instance;
        final brightness = _resolveBrightness(settings.themeMode);
        return MaterialApp(
          title: '下载管理',
          debugShowCheckedModeBanner: false,
          theme: _buildTheme(brightness),
          home: const DownloadManagerPage(),
        );
      },
    );
  }

  /// 根据主题设置解析亮度模式
  Brightness _resolveBrightness(AppThemeMode mode) {
    return switch (mode) {
      AppThemeMode.light => Brightness.light,
      AppThemeMode.dark => Brightness.dark,
      AppThemeMode.system =>
        WidgetsBinding.instance.platformDispatcher.platformBrightness,
    };
  }
}
