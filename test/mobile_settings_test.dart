import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/discovery_settings.dart';
import 'package:download_app/components/tracker_settings.dart';
import 'package:download_app/engine/discovery_nodes.dart';
import 'package:download_app/engine/engine_config.dart';
import 'package:download_app/engine/download_engine_binding.dart' show DownloadEngineBinding;
import 'package:download_app/settings_manager.dart';
import 'package:download_app/settings_page.dart';
import 'package:download_app/utils/app_colors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> openSettings(WidgetTester tester, {Brightness brightness = Brightness.light, double scale = 1}) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CupertinoApp(
        theme: CupertinoThemeData(brightness: brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: GlassNavigationShell(enableBackButtonHistoryMenu: false, child: child!),
        ),
        home: const SettingsPage(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('禁网意图在内核确认前保持待确认提示', (tester) async {
    final settings = SettingsManager.instance;
    final original = settings.networkDisabled;
    addTearDown(() {
      settings.networkDisabled = original;
      DownloadEngineBinding.destroy();
    });
    await openSettings(tester, scale: 1.5);
    settings.networkDisabled = true;
    await tester.pumpAndSettle();
    expect(find.text('正在确认禁网状态…'), findsOneWidget);
    expect(find.text('下载引擎已禁网'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置与下载、文件页使用相同的系统底色、左对齐大标题和列表排版', (tester) async {
    for (final brightness in Brightness.values) {
      await openSettings(tester, brightness: brightness);
      final context = tester.element(find.byType(SettingsBody));
      final background = CupertinoColors.systemBackground.resolveFrom(context);
      expect(tester.widget<GlassScaffold>(find.byType(GlassScaffold)).backgroundColor, background);
      for (final section in tester.widgetList<GlassGroupedSection>(find.byType(GlassGroupedSection))) {
        expect(section.surfaceStyle, GlassSurfaceStyle.solid);
        expect(section.color, background);
      }
      final title = find.text('设置');
      final style = tester.widget<Text>(title).style!;
      expect(style.fontSize, 28);
      expect(style.fontWeight, FontWeight.bold);
      expect(tester.getTopLeft(title).dx, 16);
      expect(tester.getTopLeft(find.text('外观')).dx, 16);
      expect(tester.getTopLeft(find.text('主题')).dx, 64);
      expect(tester.widget<Text>(find.text('主题')).style, AppColors(context).itemNameStyle);
      final tracker = tester.widget<Text>(find.text('Tracker')).style!;
      final count = tester.widget<Text>(find.textContaining(RegExp(r'^\d+ 个$'))).style!;
      expect(count.fontSize, tracker.fontSize);
      expect(count.fontWeight, tracker.fontWeight);
      expect(count.color, AppColors(context).secondary);
    }
  });

  testWidgets('手机横向主题选择支持深色、浅色和跟随系统', (tester) async {
    final settings = SettingsManager.instance;
    final original = settings.themeMode;
    addTearDown(() => settings.themeMode = original);
    await tester.pumpWidget(const CupertinoApp(home: SettingsBody(mobile: true)));
    await tester.pumpAndSettle();
    final picker = find.byType(GlassPalettePicker<AppThemeMode>);
    for (final (icon, mode) in [
      (CupertinoIcons.moon, AppThemeMode.dark),
      (CupertinoIcons.sun_max, AppThemeMode.light),
      (CupertinoIcons.device_desktop, AppThemeMode.system),
    ]) {
      await tester.tap(find.descendant(of: picker, matching: find.byIcon(icon)));
      await tester.pumpAndSettle();
      expect(settings.themeMode, mode);
      expect(tester.widget<GlassPalettePicker<AppThemeMode>>(picker).value, mode);
    }
  });

  testWidgets('窄屏展示共享限速和分享策略，代理不提供无效开关', (tester) async {
    await openSettings(tester);
    expect(find.byType(GlassGroupedSection), findsNWidgets(5));
    expect(find.text('禁止下载引擎联网'), findsOneWidget);
    expect(find.text('允许使用移动网络'), findsOneWidget);
    expect(find.text('下载位置'), findsNothing);
    expect(find.text('启用代理'), findsNothing);
    expect(find.textContaining('暂不支持代理'), findsOneWidget);
    expect(find.text('分享倍率'), findsOneWidget);
    expect(find.text('同时下载数'), findsOneWidget);
    expect(find.text('20 项'), findsOneWidget);
    expect(find.text('下载限速'), findsOneWidget);
    expect(find.text('上传限速'), findsOneWidget);
    expect(find.byType(GlassPullDownButton), findsNWidgets(4));
  });

  testWidgets('大字号下可切换主题，限速菜单不溢出', (tester) async {
    final original = SettingsManager.instance.themeMode;
    addTearDown(() => SettingsManager.instance.themeMode = original);
    SettingsManager.instance.themeMode = AppThemeMode.system;
    await openSettings(tester, scale: 1.5);
    await tester.tap(find.byIcon(CupertinoIcons.sun_max).hitTestable());
    await tester.pumpAndSettle();
    expect(SettingsManager.instance.themeMode, AppThemeMode.light);
    final upload = find.byType(GlassPullDownButton).last;
    await tester.ensureVisible(upload);
    await tester.pumpAndSettle();
    expect(upload.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机节点设置校验地址，保存后显示重启生效并回填已去重的地址', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await openSettings(tester, scale: 1.5);
    final engine = EngineConfig.instance;
    final original = engine.nodes;
    Future<void> openNodes() async {
      final tile = find.text('P2P 节点');
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(DiscoverySettings), findsOneWidget);
    }

    await openNodes();
    final bt = find.byKey(const ValueKey('bt_inbound'));
    final ed = find.byKey(const ValueKey('ed2k_inbound'));
    expect(tester.widget<GlassSwitch>(bt).value, isFalse);
    expect(tester.widget<GlassSwitch>(ed).value, isFalse);
    await tester.tap(ed);
    await tester.pumpAndSettle();
    expect(tester.widget<GlassSwitch>(ed).value, isTrue);
    expect(tester.widget<GlassSwitch>(bt).value, isFalse);
    final field = find.byKey(const ValueKey(DiscoveryKind.servers));
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, '127.0.0.1:4661');
    await tester.pumpAndSettle();
    expect(find.textContaining('第 1 个地址无效'), findsOneWidget);
    await tester.enterText(field, '1.1.1.1:4661\n1.1.1.1:4661');
    await tester.pumpAndSettle();
    expect(find.text('已识别 1 个节点'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('重启生效'), findsOneWidget);
    await openNodes();
    expect(tester.widget<GlassSwitch>(ed).value, isTrue);
    expect(tester.widget<GlassSwitch>(bt).value, isFalse);
    expect(tester.widget<CupertinoTextField>(field).controller!.text, '1.1.1.1:4661');
    await engine.saveNodes(original);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('深色移动端可编辑 Tracker、校验地址并返回', (tester) async {
    await openSettings(tester, brightness: Brightness.dark);
    await tester.tap(find.text('Tracker'));
    await tester.pumpAndSettle();
    expect(find.byType(TrackerSettings), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'https://example.com/announce\ninvalid');
    await tester.pumpAndSettle();
    expect(find.text('有 1 行地址无效'), findsOneWidget);
    final bar = find.descendant(of: find.byType(TrackerSettings), matching: find.byType(GlassAppBar));
    final original = tester.widget<GlassAppBar>(bar);
    await tester.enterText(find.byType(EditableText), 'https://example.com/announce2\ninvalid2');
    await tester.pump();
    expect(tester.widget<GlassAppBar>(bar), same(original));
    await tester.tap(find.text('删除行'));
    await tester.pumpAndSettle();
    expect(find.text('已识别 1 个 Tracker'), findsOneWidget);
    await tester.tap(find.byIcon(CupertinoIcons.back).hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(TrackerSettings), findsNothing);
    expect(find.text('共享限速'), findsOneWidget);
  });
}
