import 'package:download_app/download_manager_page.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    as flutter_localizations;
import 'package:material_ui/material_ui.dart';

import 'components/common/colors.dart';
import 'download_manager.dart';
import 'engine/engine_config.dart';
import 'engine/http/http_task_handler.dart';
import 'engine/magnet/magnet_task_handler.dart';
import 'log_manager.dart';
import 'network_manager.dart';
import 'settings_manager.dart';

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

    // 初始化引擎配置（获取工作目录）
    await EngineConfig.initialize();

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

    if (mounted) {
      setState(() => _initialized = true);
    }
  }

  /// 构建指定亮度的 Material 3 主题
  /// 设置全局主色，颜色由 AppleColors.highlight 提供
  ThemeData _buildTheme(Brightness brightness) {
    return ThemeData(
      useMaterial3: true,
      colorScheme:
          (brightness == Brightness.dark
                  ? ColorScheme.dark()
                  : ColorScheme.light())
              .copyWith(primary: AppleColors.highlight(brightness)),
      // 全局滚动条颜色
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(const Color(0xFF808080)),
      ),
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
                          CircularProgressIndicator(
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            '初始化中...',
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                              fontSize: 14,
                            ),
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

class _SplashAnimationState extends State<_SplashAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
    _pulse = Tween<double>(
      begin: 0.92,
      end: 1.08,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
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
                          color: widget.isDark
                              ? const Color(0xFFE0E0E0)
                              : const Color(0xFF1A1A2E),
                        ),
                      ),
                    ),
                  ),
                  // 蓝色下载箭头（第二阶段）
                  Opacity(
                    opacity: arrowOpacity,
                    child: Transform.scale(
                      scale: arrowScale * _pulse.value,
                      child: Icon(
                        Icons.arrow_downward_rounded,
                        size: 72,
                        color: widget.accent,
                      ),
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
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: widget.accent.withValues(alpha: 0.6),
              ),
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
    canvas.drawRect(
      Rect.fromLTWH(arrowCx - arrowW / 2, arrowTop, arrowW, arrowH * 0.6),
      arrowPaint,
    );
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
  bool shouldRepaint(covariant _CameraDownloadPainter old) =>
      old.color != color;
}
