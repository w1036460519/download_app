import 'package:flutter/material.dart';
import 'package:download_app/download_manager_page.dart';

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

  /// Cupertino systemBlue 色值
  static const _primaryBlue = Color(0xFF007AFF);

  static final _lightTheme = ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: _primaryBlue,
      brightness: Brightness.light,
    ).copyWith(primary: _primaryBlue),
    useMaterial3: true,
  );

  static final _darkTheme = ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: _primaryBlue,
      brightness: Brightness.dark,
    ).copyWith(primary: _primaryBlue),
    useMaterial3: true,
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
