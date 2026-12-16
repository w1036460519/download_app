import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/tracker_settings.dart';
import 'package:download_app/settings_manager.dart';
import 'package:download_app/settings_page.dart';
import 'package:download_app/utils/app_colors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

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

  testWidgets('窄屏设置页可编辑代理，非法端口提示错误，取消后清除草稿', (tester) async {
    await openSettings(tester);
    expect(find.byType(GlassGroupedSection), findsNWidgets(4));
    expect(find.text('允许使用移动网络'), findsOneWidget);
    expect(find.text('下载位置'), findsNothing);
    final proxy = find.byWidgetPredicate((widget) => widget is GlassSwitch && widget.semanticLabel == '启用代理');
    final fields = find.byType(GlassTextField);
    await tester.tap(proxy);
    await tester.pumpAndSettle();
    expect(fields, findsNWidgets(4));
    expect(tester.widget<GlassTextField>(fields.last).obscureText, isTrue);
    for (final label in ['取消', '保存']) {
      final button = find.widgetWithText(GlassButton, label);
      expect(tester.widget<GlassButton>(button).surfaceStyle, GlassSurfaceStyle.solid);
    }

    await tester.enterText(fields.first, '127.0.0.1');
    await tester.enterText(fields.at(1), '65536');
    await tester.ensureVisible(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1–65535'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(fields, findsNothing);
    expect(tester.widget<GlassSwitch>(proxy).value, isFalse);
    await tester.tap(proxy);
    await tester.pumpAndSettle();
    expect(tester.widget<GlassTextField>(fields.first).controller!.text, isEmpty);
    expect(tester.widget<GlassTextField>(fields.at(1)).controller!.text, isEmpty);
  });

  testWidgets('大字号下可切换主题，键盘弹出时保留代理密码并避让输入框', (tester) async {
    final original = SettingsManager.instance.themeMode;
    addTearDown(() => SettingsManager.instance.themeMode = original);
    addTearDown(tester.view.resetViewInsets);
    SettingsManager.instance.themeMode = AppThemeMode.system;
    await openSettings(tester, scale: 1.5);
    expect(find.byType(GlassPalettePicker<AppThemeMode>), findsOneWidget);
    await tester.tap(find.byIcon(CupertinoIcons.sun_max).hitTestable());
    await tester.pumpAndSettle();
    expect(SettingsManager.instance.themeMode, AppThemeMode.light);
    final proxy = find.byWidgetPredicate((w) => w is GlassSwitch && w.semanticLabel == '启用代理');
    await tester.ensureVisible(proxy);
    await tester.tap(proxy);
    await tester.pumpAndSettle();
    final password = find.byType(GlassTextField).last;
    await tester.ensureVisible(password);
    await tester.enterText(password, 'example');
    tester.view.viewInsets = FakeViewPadding(bottom: 280 * tester.view.devicePixelRatio);
    await tester.pumpAndSettle();
    expect(tester.widget<GlassTextField>(password).controller!.text, 'example');
    expect(tester.getBottomLeft(find.byType(EditableText).last).dy, lessThanOrEqualTo(420));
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
    expect(find.text('启用代理'), findsOneWidget);
  });
}
