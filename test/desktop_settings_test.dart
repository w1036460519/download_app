import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/pages/desktop/desktop_drawer.dart';
import 'package:download_app/pages/desktop/home_desktop_page.dart';
import 'package:download_app/settings_manager.dart';
import 'package:download_app/settings_page.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' show GlassSwitch, GlassButton, GlassButtonStyle;

void main() {
  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(920, 760),
    Brightness brightness = Brightness.light,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CupertinoApp(
        theme: CupertinoThemeData(brightness: brightness),
        home: const HomeDesktopPage(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    testWidgets('桌面设置 $brightness 适配最小窗口，三种外观立即切换', (tester) async {
      final settings = SettingsManager.instance;
      final original = settings.themeMode;
      addTearDown(() => settings.themeMode = original);
      await show(tester, size: const Size(680, 480), brightness: brightness);
      expect(find.byType(SettingsBody), findsOneWidget);
      expect(find.text('下载位置'), findsOneWidget);
      expect(find.text('允许使用移动网络'), findsNothing);
      for (final mode in AppThemeMode.values) {
        await tester.tap(find.text(mode.description));
        await tester.pumpAndSettle();
        expect(settings.themeMode, mode);
      }
      await tester.binding.setSurfaceSize(const Size(1300, 800));
      await tester.pumpAndSettle();
      expect(find.text('启用代理'), findsOneWidget);
      expect(tester.getTopLeft(find.text('设置').last).dy, closeTo(20, 1));
      await tester.tap(find.text('3 倍'));
      await tester.pumpAndSettle();
      expect(find.text('10 倍'), findsOneWidget);
      await tester.tapAt(const Offset(20, 390));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('边栏与添加任务共用原生 prominent 样式，悬停底色随鼠标移出消失', (tester) async {
    await show(tester);
    final task = find.byIcon(CupertinoIcons.arrow_down_circle).first;
    final files = find.byIcon(CupertinoIcons.folder).first;
    final settings = find.byIcon(CupertinoIcons.gear_alt_fill);
    BoxDecoration style(Finder icon) =>
        tester
                .widget<AnimatedContainer>(find.ancestor(of: icon, matching: find.byType(AnimatedContainer)).first)
                .decoration!
            as BoxDecoration;
    GlassButton button(Finder icon) =>
        tester.widget<GlassButton>(find.ancestor(of: icon, matching: find.byType(GlassButton)));
    expect(button(settings).style, GlassButtonStyle.prominent);
    expect(button(settings).isSelected, isTrue);
    expect(button(task).style, GlassButtonStyle.transparent);
    expect(button(files).style, GlassButtonStyle.transparent);
    expect(button(settings).tintColor, isNull);
    expect(style(settings).color, CupertinoColors.transparent);
    expect(tester.widget<Icon>(settings).color, CupertinoColors.white);
    expect(style(task).color, CupertinoColors.transparent);
    expect(style(files).boxShadow, isNull);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(files));
    await tester.pumpAndSettle();
    expect(style(files).boxShadow, isNull);
    expect(style(files).color!.a, closeTo(.07, .001));
    expect(style(settings).color, CupertinoColors.transparent);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(style(files).boxShadow, isNull);
    expect(style(files).color, CupertinoColors.transparent);
    await tester.tap(task);
    await tester.pumpAndSettle();
    final activeTask = find.byIcon(CupertinoIcons.arrow_down_circle_fill).first;
    expect(style(activeTask).color, CupertinoColors.transparent);
    for (final action in [button(activeTask), button(find.text('添加任务').first)]) {
      expect(action.style, GlassButtonStyle.prominent);
      expect(action.tintColor, isNull);
      expect(action.color, isNull);
    }
    expect(style(find.byIcon(CupertinoIcons.gear_alt).first).color, CupertinoColors.transparent);
  });

  testWidgets('折叠边栏保留代理草稿，窄窗口可使用图标导航', (tester) async {
    final settings = SettingsManager.instance;
    final original = settings.nickname;
    addTearDown(() => settings.nickname = original);
    settings.nickname = '灵动的小龙';
    await show(tester, size: const Size(680, 760));
    expect(find.text('轻取'), findsNothing);
    expect(find.text('未登录'), findsNothing);
    final avatar = find.byKey(const ValueKey('guest-avatar'));
    expect(tester.getCenter(avatar).dx, closeTo(tester.getCenter(find.text('灵动的小龙')).dx, .5));
    expect(tester.getBottomLeft(avatar).dy, lessThan(tester.getTopLeft(find.text('灵动的小龙')).dy));
    expect(find.text('灵动的小龙'), findsOneWidget);
    expect(find.byKey(const ValueKey('guest-avatar')), findsOneWidget);
    await tester.tap(find.byType(GlassSwitch));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoTextField).first, 'example.org');
    final toggle = find.byIcon(CupertinoIcons.sidebar_left);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('灵动的小龙'), findsNothing);
    expect(find.byKey(const ValueKey('guest-avatar')), findsOneWidget);
    expect(find.text('example.org'), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(576, 480));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.arrow_down_circle).first);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsBody), findsNothing);
    await tester.tap(find.byIcon(CupertinoIcons.gear_alt).first);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsBody), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('灵动的小龙'), findsOneWidget);
  });

  testWidgets('Tracker 侧栏显示去重计数、拦截错误并支持 Esc 关闭', (tester) async {
    await show(tester);
    await tester.tap(find.text('管理'));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopDrawer), findsOneWidget);
    final edit = find.byType(EditableText);
    await tester.enterText(edit, 'https://example.org/announce\ninvalid');
    await tester.pumpAndSettle();
    expect(find.text('有 1 行地址无效'), findsOneWidget);
    expect(tester.widget<GlassButton>(find.widgetWithText(GlassButton, '保存')).enabled, isFalse);
    await tester.enterText(edit, 'udp://example.org:80\nudp://example.org:80');
    await tester.pumpAndSettle();
    expect(find.text('已识别 1 个 Tracker'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(DesktopDrawer), findsNothing);
    expect(find.text('下载位置'), findsOneWidget);
  });

  testWidgets('代理表单支持切换协议、校验和撤销', (tester) async {
    await show(tester, size: const Size(680, 590));
    final proxy = find.byType(GlassSwitch);
    await tester.ensureVisible(proxy);
    await tester.pumpAndSettle();
    await tester.tap(proxy);
    await tester.pumpAndSettle();
    final fields = find.byType(CupertinoTextField);
    expect(fields, findsNWidgets(4));
    expect(tester.widget<CupertinoTextField>(fields.last).obscureText, isTrue);
    expect(tester.getBottomLeft(find.text('保存')).dy, lessThan(590));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SOCKS5').first);
    await tester.pumpAndSettle();
    await tester.enterText(fields.first, '127.0.0.1');
    await tester.enterText(fields.at(1), '65536');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1–65535'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(fields, findsNothing);
  });
}
