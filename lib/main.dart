import 'package:download_app/download_manager_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'download_manager.dart';
import 'engine/http/http_task_handler.dart';
import 'engine/magnet/magnet_task_handler.dart';
import 'log_manager.dart';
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
  DownloadManager.instance.registerHandler(MagnetTaskHandler.instance);
  DownloadManager.instance.registerHandler(HttpTaskHandler.instance);

  // 初始化处理器并加载任务
  await DownloadManager.instance.initializeHandlers();
  await DownloadManager.instance.loadTasks();

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // ============================================================
  // Apple HIG 官方色値常量
  // 来源：https://developer.apple.com/design/human-interface-guidelines/color
  // 原则：仅保留 Apple HIG 页面可查到精确 HEX 的官方色値
  // ============================================================

  // ------ System Colors — 为交互指定语义色 ------
  // 来源：SwiftUI / UIKit System Colors，亮色/暗色均为 Apple 官方提取精确值

  /// Blue — 亮 #0088FF / 暗 #0091FF
  static const _blue = Color(0xFF0088FF);
  static const _blueDark = Color(0xFF0091FF);

  /// Green — 亮 #34C759 / 暗 #30D158
  static const _green = Color(0xFF34C759);
  static const _greenDark = Color(0xFF30D158);

  /// Orange — 亮 #FF8D28 / 暗 #FF9230
  static const _orange = Color(0xFFFF8D28);
  static const _orangeDark = Color(0xFFFF9230);

  /// Red — 亮 #FF383C / 暗 #FF4245
  static const _red = Color(0xFFFF383C);
  static const _redDark = Color(0xFFFF4245);

  /// Yellow — 亮 #FFCC00 / 暗 #FFD600
  static const _yellow = Color(0xFFFFCC00);
  static const _yellowDark = Color(0xFFFFD600);

  /// Purple — 亮 #CB30E0 / 暗 #DB34F2
  static const _purple = Color(0xFFCB30E0);
  static const _purpleDark = Color(0xFFDB34F2);

  /// Pink — 亮 #FF2D55 / 暗 #FF375F
  static const _pink = Color(0xFFFF2D55);
  static const _pinkDark = Color(0xFFFF375F);

  /// Brown — 亮 #AC7F5E / 暗 #B78A66
  static const _brown = Color(0xFFAC7F5E);
  static const _brownDark = Color(0xFFB78A66);

  /// Mint — 亮 #00C8B3 / 暗 #00DAC3
  static const _mint = Color(0xFF00C8B3);
  static const _mintDark = Color(0xFF00DAC3);

  /// Teal — 亮 #00C3D0 / 暗 #00D2E0
  static const _teal = Color(0xFF00C3D0);
  static const _tealDark = Color(0xFF00D2E0);

  /// Cyan — 亮 #00C0E8 / 暗 #3CD3FE
  static const _cyan = Color(0xFF00C0E8);
  static const _cyanDark = Color(0xFF3CD3FE);

  /// Indigo — 亮 #6155F5 / 暗 #6D7CFF
  static const _indigo = Color(0xFF6155F5);
  static const _indigoDark = Color(0xFF6D7CFF);

  // ------ systemGray 阶梯 — Apple 官方公开的唯一精确 HEX 系列 ------
  // 同时用于背景、分割线、占位文字等语义色的精确来源

  /// systemGray — 亮/暗均 #8E8E93
  static const _gray = Color(0xFF8E8E93);

  /// systemGray2 — 亮 #AEAEB2 / 暗 #636366
  static const _gray2 = Color(0xFFAEAEB2);
  static const _gray2Dark = Color(0xFF636366);

  /// systemGray3 — 亮 #C7C7CC / 暗 #48484A
  static const _gray3 = Color(0xFFC7C7CC);
  static const _gray3Dark = Color(0xFF48484A);

  /// systemGray4 — 亮 #D1D1D6 / 暗 #3A3A3C
  static const _gray4 = Color(0xFFD1D1D6);
  static const _gray4Dark = Color(0xFF3A3A3C);

  /// systemGray5 — 亮 #E5E5EA / 暗 #2C2C2E
  static const _gray5 = Color(0xFFE5E5EA);
  static const _gray5Dark = Color(0xFF2C2C2E);

  /// systemGray6 — 亮 #F2F2F7 / 暗 #1C1C1E
  static const _gray6 = Color(0xFFF2F2F7);
  static const _gray6Dark = Color(0xFF1C1C1E);

  static final _lightTheme = ThemeData(
    colorScheme: const ColorScheme(
      brightness: Brightness.light,
      // 交互色全部使用 Apple 官方 System Colors
      primary: _blue,
      onPrimary: Colors.white,
      // primaryContainer 用 systemGray5 亮，较主色更浅，适合容器背景
      primaryContainer: _gray5,
      onPrimaryContainer: Colors.black,
      secondary: _green,
      onSecondary: Colors.white,
      secondaryContainer: _gray5,
      onSecondaryContainer: Colors.black,
      tertiary: _orange,
      onTertiary: Colors.white,
      tertiaryContainer: _gray5,
      onTertiaryContainer: Colors.black,
      error: _red,
      onError: Colors.white,
      errorContainer: _gray4,
      onErrorContainer: _red,
      // 背景色全部使用 systemGray6/5 亮
      surface: _gray6, // systemGroupedBackground 亮
      onSurface: Colors.black,
      surfaceContainerHighest: _gray3, // separator 亮
      outline: _gray, // tertiaryLabel 亮
      outlineVariant: _gray3, // 细分割线
      shadow: Colors.black,
    ),
    scaffoldBackgroundColor: _gray6,
    cardTheme: const CardThemeData(color: Colors.white, elevation: 0),
    appBarTheme: const AppBarTheme(
      backgroundColor: _gray6,
      foregroundColor: Colors.black,
      elevation: 0,
    ),
    dividerTheme: const DividerThemeData(color: _gray3),
    navigationBarTheme: const NavigationBarThemeData(
      indicatorColor: Colors.transparent, // 去掉默认圆形选中指示器背景
      iconTheme: WidgetStatePropertyAll(IconThemeData(color: _blue)),
      labelTextStyle: WidgetStateProperty.fromMap({
        WidgetState.selected: TextStyle(
          color: _blue,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
        WidgetState.any: TextStyle(fontSize: 12),
      }),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        // 未选中：systemGray5 亮 #E5E5EA；选中：系统蓝色
        backgroundColor: WidgetStateProperty.fromMap({
          WidgetState.selected: _blue,
          WidgetState.any: _gray5,
        }),
        foregroundColor: WidgetStateProperty.fromMap({
          WidgetState.selected: Colors.white,
          WidgetState.any: Colors.black,
        }),
        // 去掉边框线
        side: const WidgetStatePropertyAll(BorderSide.none),
      ),
    ),
    useMaterial3: true,
    textTheme: const TextTheme(bodyMedium: TextStyle(fontSize: 16)),
    inputDecorationTheme: const InputDecorationTheme(
      hintStyle: TextStyle(color: _gray3), // placeholderText 亮 = systemGray3
    ),
  );

  static final _darkTheme = ThemeData(
    colorScheme: const ColorScheme(
      brightness: Brightness.dark,
      primary: _blueDark,
      onPrimary: Colors.white,
      primaryContainer: _gray4Dark, // systemGray4 暗
      onPrimaryContainer: Colors.white,
      secondary: _greenDark,
      onSecondary: Colors.white,
      secondaryContainer: _gray4Dark,
      onSecondaryContainer: Colors.white,
      tertiary: _orangeDark,
      onTertiary: Colors.white,
      tertiaryContainer: _gray4Dark,
      onTertiaryContainer: Colors.white,
      error: _redDark,
      onError: Colors.white,
      errorContainer: _gray3Dark, // systemGray3 暗
      onErrorContainer: _redDark,
      surface: _gray6Dark, // systemGroupedBackground 暗
      onSurface: Colors.white,
      surfaceContainerHighest: _gray3Dark, // separator 暗
      outline: _gray, // tertiaryLabel 暗
      outlineVariant: _gray3Dark,
      shadow: Colors.black,
    ),
    scaffoldBackgroundColor: _gray6Dark,
    cardTheme: const CardThemeData(
      color: _gray5Dark,
      elevation: 0,
    ), // secondarySystemGroupedBackground 暗
    appBarTheme: const AppBarTheme(
      backgroundColor: _gray6Dark,
      foregroundColor: Colors.white,
      elevation: 0,
    ),
    dividerTheme: const DividerThemeData(color: _gray3Dark),
    navigationBarTheme: const NavigationBarThemeData(
      indicatorColor: Colors.transparent,
      iconTheme: WidgetStatePropertyAll(IconThemeData(color: _blueDark)),
      labelTextStyle: WidgetStateProperty.fromMap({
        WidgetState.selected: TextStyle(
          color: _blueDark,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
        WidgetState.any: TextStyle(fontSize: 12),
      }),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        // 未选中：systemGray5 暗 #2C2C2E；选中：系统蓝色暗变体
        backgroundColor: WidgetStateProperty.fromMap({
          WidgetState.selected: _blueDark,
          WidgetState.any: _gray5Dark,
        }),
        foregroundColor: WidgetStateProperty.fromMap({
          WidgetState.selected: Colors.white,
          WidgetState.any: Colors.white,
        }),
        // 去掉边框线
        side: const WidgetStatePropertyAll(BorderSide.none),
      ),
    ),
    useMaterial3: true,
    textTheme: const TextTheme(bodyMedium: TextStyle(fontSize: 16)),
    inputDecorationTheme: const InputDecorationTheme(
      hintStyle: TextStyle(
        color: _gray2Dark,
      ), // placeholderText 暗 = systemGray2 暗
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsManager.instance,
      builder: (context, child) {
        final settings = SettingsManager.instance;
        return MaterialApp(
          title: '下载管理',
          debugShowCheckedModeBanner: false,
          theme: _lightTheme,
          darkTheme: _darkTheme,
          themeMode: _resolveThemeMode(settings.themeMode),
          home: const DownloadManagerPage(),
        );
      },
    );
  }

  /// 将应用主题模式映射为 Material ThemeMode
  ThemeMode _resolveThemeMode(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.light:
        return ThemeMode.light;
      case AppThemeMode.dark:
        return ThemeMode.dark;
      case AppThemeMode.system:
        return ThemeMode.system;
    }
  }
}
