import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/download_manager_page.dart';
import 'package:flutter_localizations/flutter_localizations.dart' as flutter_localizations;
import 'package:material_ui/material_ui.dart';

import 'components/common/colors.dart';
import 'components/common/sizes.dart';
import 'engine/download_task_handler.dart';
import 'engine/engine_config.dart';
import 'log_manager.dart';
import 'network_manager.dart';
import 'settings_manager.dart';
import 'utils/responsive_layout.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  bool _initialized = false;

  // ============================================================
  // Material 3 主题配置
  // 仅传递 brightness，颜色由组件层 AppleColors 直接控制
  // ============================================================

  @override
  void initState() {
    super.initState();
    // 首帧渲染完成后再初始化，避免阻塞 UI 显示
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bootstrap();
    });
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

  /// 按亮度构建对接 Cupertino 语义色的 ColorScheme
  ///
  /// role 定义依据 M3 官方规范（https://m3.material.io/styles/color/roles），
  /// 不经种子色 HCT 派生，逐项显式对接 CupertinoColors：
  /// - 强调色三组（primary/secondary/tertiary）统一取 systemBlue（Apple 单强调色哲学）；
  /// - 中性色按表面层级逐档映射 systemBackground / systemGray 系语义色；
  /// - outline ← opaqueSeparator、outlineVariant ← separator；
  /// - error ← systemRed；surfaceTint 置透明（Apple 表面分层无 elevation 叠色概念）。
  ColorScheme _cupertinoColorScheme(Brightness brightness) {
    // 无 Cupertino 官方对应值的容器类 role，由强调色派生（亮档混白、暗档深化）
    const containerLight = Color(0xFFD9EBFF); // primaryContainer 亮档
    const containerDark = Color(0xFF0A3A76); // primaryContainer 暗档
    const onContainerLight = Color(0xFF00284D); // 容器上的内容色（亮档深蓝）
    const onContainerDark = Color(0xFFD9EBFF); // 容器上的内容色（暗档淡蓝）
    const containerDim = Color(0xFFB0D5FF); // primaryFixedDim：容器色加深一档
    const containerActive = Color(0xFF004A8F); // 容器上可交互元素色
    const errorContainerLight = Color(0xFFFFE0DE); // errorContainer 亮档
    const errorContainerDark = Color(0xFF5C1310); // errorContainer 暗档

    final isDark = brightness == Brightness.dark;
    final container = isDark ? containerDark : containerLight;
    final onContainer = isDark ? onContainerDark : onContainerLight;

    // 基础构造仅提供 brightness，未显式对接的 role 保留基线值（均为中性色，无紫调）
    return (isDark ? ColorScheme.dark() : ColorScheme.light()).copyWith(
      // ── 强调色：Apple 单强调色哲学，三组统一取 systemBlue ──
      primary: AppleColors.blue(brightness),
      onPrimary: Colors.white,
      primaryContainer: container,
      onPrimaryContainer: onContainer,
      secondary: AppleColors.blue(brightness),
      onSecondary: Colors.white,
      secondaryContainer: container,
      onSecondaryContainer: onContainer,
      tertiary: AppleColors.blue(brightness),
      onTertiary: Colors.white,
      tertiaryContainer: container,
      onTertiaryContainer: onContainer,
      // Fixed 系：亮暗模式不变的容器色，取亮档定值
      primaryFixed: containerLight,
      primaryFixedDim: containerDim,
      onPrimaryFixed: onContainerLight,
      onPrimaryFixedVariant: containerActive,
      secondaryFixed: containerLight,
      secondaryFixedDim: containerDim,
      onSecondaryFixed: onContainerLight,
      onSecondaryFixedVariant: containerActive,
      tertiaryFixed: containerLight,
      tertiaryFixedDim: containerDim,
      onTertiaryFixed: onContainerLight,
      onTertiaryFixedVariant: containerActive,
      // ── 错误色：systemRed ──
      error: AppleColors.systemRed(brightness),
      onError: Colors.white,
      errorContainer: isDark ? errorContainerDark : errorContainerLight,
      onErrorContainer: isDark ? errorContainerLight : errorContainerDark,
      // ── 中性色：表面层级逐档对接 Cupertino 背景与灰阶语义色 ──
      surface: AppleColors.background(brightness),
      onSurface: AppleColors.label(brightness),
      onSurfaceVariant: AppleColors.secondaryLabel(brightness),
      surfaceContainerLowest: AppleColors.background(brightness),
      surfaceContainerLow: AppleColors.gray6(brightness),
      surfaceContainer: AppleColors.gray6(brightness),
      surfaceContainerHigh: AppleColors.tertiarySystemBackground(brightness),
      surfaceContainerHighest: AppleColors.gray5(brightness),
      surfaceDim: isDark ? AppleColors.background(brightness) : AppleColors.gray6(brightness),
      surfaceBright: isDark ? AppleColors.gray5(brightness) : AppleColors.background(brightness),
      outline: AppleColors.border(brightness),
      outlineVariant: AppleColors.separator(brightness),
      // ── 反色系：snackbar/tooltip 场景（背景与文字互为反相，强调色取对侧亮度的蓝）──
      inverseSurface: isDark ? AppleColors.gray6(Brightness.light) : AppleColors.gray5(Brightness.dark),
      onInverseSurface: isDark ? AppleColors.label(Brightness.light) : AppleColors.label(Brightness.dark),
      inversePrimary: isDark ? AppleColors.blue(Brightness.light) : AppleColors.blue(Brightness.dark),
      // ── 遮罩与阴影 ──
      shadow: Colors.black,
      scrim: Colors.black,
      surfaceTint: Colors.transparent,
    );
  }

  /// 构建指定亮度的 Material 3 主题
  ///
  /// ColorScheme 由 [_cupertinoColorScheme] 按 M3 role 定义逐项对接 Cupertino 语义色。
  ThemeData _buildTheme(Brightness brightness) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: _cupertinoColorScheme(brightness),
      // 全局滚动条颜色
      scrollbarTheme: ScrollbarThemeData(thumbColor: WidgetStateProperty.all(const Color(0xFF808080))),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SettingsManager.instance,
      builder: (context, child) {
        return MaterialApp(
          title: '下载管理',
          debugShowCheckedModeBanner: false,
          localizationsDelegates: [
            ...GlobalMaterialLocalizations.delegates,
            ...flutter_localizations.GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
          builder: (context, child) {
            final brightness = Theme.of(context).brightness;
            final screenType = ScreenBreakpoints.typeOf(MediaQuery.sizeOf(context).width);
            final baseTheme = CupertinoThemeData(
              brightness: brightness,
              primaryColor: AppleColors.blue(brightness),
              applyThemeToAll: true,
            );
            final defaultTextTheme = baseTheme.textTheme;
            final textTheme = defaultTextTheme.copyWith(
              // 字体配置
              textStyle: defaultTextTheme.textStyle.copyWith(fontSize: AppleSizes.body(screenType)),
              actionTextStyle: defaultTextTheme.actionTextStyle.copyWith(fontSize: AppleSizes.body(screenType)),
              actionSmallTextStyle: defaultTextTheme.actionSmallTextStyle.copyWith(
                fontSize: AppleSizes.subheadline(screenType),
              ),
              navTitleTextStyle: defaultTextTheme.navTitleTextStyle.copyWith(fontSize: AppleSizes.body(screenType)),
              navLargeTitleTextStyle: defaultTextTheme.navLargeTitleTextStyle.copyWith(
                fontSize: AppleSizes.largeTitle(screenType),
              ),
            );
            return DefaultTextStyle(
              // 正文样式同步注入 DefaultTextStyle：FormRow child、页面裸 Text 等
              // 未显式指定样式的文字与主题分档一致（否则落到 MaterialApp 的 bodyMedium 14pt）
              style: textTheme.textStyle.copyWith(
                color: CupertinoDynamicColor.maybeResolve(textTheme.textStyle.color, context),
              ),
              child: CupertinoTheme(
                data: baseTheme.copyWith(textTheme: textTheme),
                child: child!,
              ),
            );
          },
          themeMode: switch (SettingsManager.instance.themeMode) {
            AppThemeMode.light => ThemeMode.light,
            AppThemeMode.dark => ThemeMode.dark,
            AppThemeMode.system => ThemeMode.system,
          },
          theme: _buildTheme(Brightness.light),
          darkTheme: _buildTheme(Brightness.dark),
          home: Stack(
            children: [
              const DownloadManagerPage(),
              if (!_initialized)
                Positioned.fill(
                  child: Container(
                    color: Theme.of(context).colorScheme.surface,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: Theme.of(context).colorScheme.primary),
                          const SizedBox(height: 16),
                          Text(
                            '初始化中...',
                            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 14),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 启动动画：摄像机+下载图标 → 蓝色下载箭头，带脉冲呼吸效果。
///
/// 动画分两阶段：
/// 1. 摄像机图标（含下载箭头）淡入放大
/// 2. 摄像机淡出，蓝色下载箭头淡入放大
/// 全程伴随脉冲呼吸 + 底部加载指示器。
class _SplashAnimation extends StatefulWidget {
  final Color accent;
  final bool isDark;

  const _SplashAnimation({required this.accent, required this.isDark});

  @override
  State<_SplashAnimation> createState() => _SplashAnimationState();
}

class _SplashAnimationState extends State<_SplashAnimation> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat();
    _pulse = Tween<double>(begin: 0.92, end: 1.08).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final t = _ctrl.value;
        // 0.0–0.45: 摄像机图标阶段
        // 0.45–0.55: 过渡
        // 0.55–1.0: 下载箭头阶段
        final cameraOpacity = t < 0.45
            ? 1.0
            : t < 0.55
            ? 1.0 - (t - 0.45) / 0.1
            : 0.0;
        final arrowOpacity = t < 0.45
            ? 0.0
            : t < 0.55
            ? (t - 0.45) / 0.1
            : 1.0;
        final cameraScale = t < 0.45 ? 0.85 + 0.15 * (t / 0.45) : 1.0;
        final arrowScale = t < 0.55 ? 0.85 : 0.85 + 0.15 * ((t - 0.55) / 0.45);

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 图标区域
            SizedBox(
              width: 120,
              height: 120,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // 摄像机 + 下载箭头（第一阶段）
                  Opacity(
                    opacity: cameraOpacity,
                    child: Transform.scale(
                      scale: cameraScale * _pulse.value,
                      child: CustomPaint(
                        size: const Size(80, 80),
                        painter: _CameraDownloadPainter(
                          color: widget.isDark ? const Color(0xFFE0E0E0) : const Color(0xFF1A1A2E),
                        ),
                      ),
                    ),
                  ),
                  // 蓝色下载箭头（第二阶段）
                  Opacity(
                    opacity: arrowOpacity,
                    child: Transform.scale(
                      scale: arrowScale * _pulse.value,
                      child: Icon(Icons.arrow_downward_rounded, size: 72, color: widget.accent),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            // 底部加载指示器
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: widget.accent.withValues(alpha: 0.6)),
            ),
          ],
        );
      },
    );
  }
}

/// 绘制摄像机图标 + 内部下载箭头（对应第一张参考图）。
class _CameraDownloadPainter extends CustomPainter {
  final Color color;

  _CameraDownloadPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final bodySize = size.width * 0.62;
    final bodyLeft = cx - bodySize / 2 - size.width * 0.06;
    final bodyTop = cy - bodySize / 2;
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(bodyLeft, bodyTop, bodySize, bodySize),
      const Radius.circular(6),
    );

    // 摄像机主体
    final bodyPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawRRect(bodyRect, bodyPaint);

    // 摄像机镜头（右侧梯形）
    final lensWidth = size.width * 0.22;
    final lensHeight = bodySize * 0.55;
    final lensPath = Path()
      ..moveTo(bodyLeft + bodySize, cy - lensHeight / 2)
      ..lineTo(bodyLeft + bodySize + lensWidth, cy - lensHeight / 3)
      ..lineTo(bodyLeft + bodySize + lensWidth, cy + lensHeight / 3)
      ..lineTo(bodyLeft + bodySize, cy + lensHeight / 2)
      ..close();
    canvas.drawPath(lensPath, bodyPaint);

    // 内部下载箭头
    final arrowPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final arrowCx = bodyLeft + bodySize / 2;
    final arrowTop = bodyTop + bodySize * 0.18;
    final arrowW = bodySize * 0.22;
    final arrowH = bodySize * 0.42;
    // 箭头杆
    canvas.drawRect(Rect.fromLTWH(arrowCx - arrowW / 2, arrowTop, arrowW, arrowH * 0.6), arrowPaint);
    // 箭头头部
    final headH = arrowH * 0.45;
    final headW = arrowW * 2.2;
    final headPath = Path()
      ..moveTo(arrowCx - headW / 2, arrowTop + arrowH * 0.5)
      ..lineTo(arrowCx + headW / 2, arrowTop + arrowH * 0.5)
      ..lineTo(arrowCx, arrowTop + arrowH * 0.5 + headH)
      ..close();
    canvas.drawPath(headPath, arrowPaint);
  }

  @override
  bool shouldRepaint(covariant _CameraDownloadPainter old) => old.color != color;
}
