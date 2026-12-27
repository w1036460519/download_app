import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/pages/desktop/desktop_drawer.dart';
import 'package:download_app/pages/desktop/home_desktop_page.dart';
import 'package:download_app/engine/download_engine_binding.dart' show DownloadEngineBinding;
import 'package:download_app/settings_manager.dart';
import 'package:download_app/settings_page.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' show GlassButton, GlassButtonStyle, GlassSwitch;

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

  testWidgets('禁网意图在内核确认前保持待确认提示', (tester) async {
    final settings = SettingsManager.instance;
    final original = settings.networkDisabled;
    addTearDown(() {
      settings.networkDisabled = original;
      DownloadEngineBinding.destroy();
    });
    await show(tester, size: const Size(680, 480));
    settings.networkDisabled = true;
    await tester.pumpAndSettle();
    expect(find.text('正在确认禁网状态…'), findsOneWidget);
    expect(find.text('下载引擎已禁网'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面最小窗口可编辑 P2P 节点，关闭丢弃未保存的更改', (tester) async {
    await show(tester, size: const Size(680, 480));
    expect(find.text('禁止下载引擎联网'), findsOneWidget);
    await tester.ensureVisible(find.text('配置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('配置'));
    await tester.pumpAndSettle();
    final bt = find.byKey(const ValueKey('bt_inbound'));
    final ed = find.byKey(const ValueKey('ed2k_inbound'));
    expect(tester.widget<GlassSwitch>(bt).value, isFalse);
    expect(tester.widget<GlassSwitch>(ed).value, isFalse);
    await tester.tap(bt);
    await tester.pumpAndSettle();
    expect(tester.widget<GlassSwitch>(bt).value, isTrue);
    expect(tester.widget<GlassSwitch>(ed).value, isFalse);
    final field = find.byType(EditableText).first;
    await tester.enterText(field, '1.1.1.1:4661');
    await tester.pumpAndSettle();
    expect(find.text('已识别 1 个节点'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.textContaining('未设置'), findsOneWidget);
    expect(find.byType(DesktopDrawer), findsNothing);
    await tester.tap(find.text('配置'));
    await tester.pumpAndSettle();
    expect(tester.widget<GlassSwitch>(bt).value, isFalse);
    expect(tester.widget<GlassSwitch>(ed).value, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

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
      expect(find.text('启用代理'), findsNothing);
      expect(find.text('共享限速'), findsOneWidget);
      expect(tester.getTopLeft(find.text('设置').last).dy, closeTo(20, 1));
      await tester.tap(find.text('不限'));
      await tester.pumpAndSettle();
      expect(find.text('3 倍'), findsOneWidget);
      expect(find.text('关闭'), findsOneWidget);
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

  testWidgets('折叠边栏保留分享策略，窄窗口可使用图标导航', (tester) async {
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
    expect(find.text('不限'), findsOneWidget);
    final toggle = find.byIcon(CupertinoIcons.sidebar_left);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('灵动的小龙'), findsNothing);
    expect(find.byKey(const ValueKey('guest-avatar')), findsOneWidget);
    expect(find.text('不限'), findsOneWidget);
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

  testWidgets('最小窗口的分享倍率菜单可以滚到末项，点击外部收起', (tester) async {
    // 弹出层通过 View 计算屏幕边界，只修改布局约束会沿用默认的 800 × 600。
    tester.view.physicalSize = const Size(680, 480) * tester.view.devicePixelRatio;
    addTearDown(tester.view.resetPhysicalSize);
    await show(tester, size: const Size(680, 480));
    await tester.ensureVisible(find.text('不限'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('不限'));
    await tester.pumpAndSettle();
    final last = find.text('10 倍');
    final before = tester.getCenter(last);
    final position = tester.getCenter(find.text('3 倍'));
    await tester.sendEventToBinding(PointerScrollEvent(position: position, scrollDelta: const Offset(0, 300)));
    await tester.pumpAndSettle();
    expect(tester.getCenter(last).dy, lessThan(before.dy));
    expect(tester.getBottomLeft(last).dy, lessThanOrEqualTo(480));
    expect(last.hitTestable(), findsOneWidget);
    await tester.tapAt(const Offset(20, 390));
    await tester.pumpAndSettle();
    expect(find.text('10 倍'), findsNothing);
  });

  testWidgets('共享限速分别展示上下行，提交失败时不显示假成功', (tester) async {
    await show(tester, size: const Size(680, 590));
    expect(find.text('同时下载数'), findsOneWidget);
    expect(find.text('20 项'), findsOneWidget);
    expect(find.text('下载限速'), findsOneWidget);
    expect(find.text('上传限速'), findsOneWidget);
    expect(find.text('未读取'), findsNWidgets(2));
    final download = find.text('未读取').first;
    await tester.ensureVisible(download);
    await tester.pumpAndSettle();
    await tester.tap(download);
    await tester.pumpAndSettle();
    await tester.tap(find.text('128 KiB/s'));
    await tester.pumpAndSettle();
    expect(find.text('设置未完成'), findsOneWidget);
    await tester.tap(find.text('好'));
    await tester.pumpAndSettle();
    expect(find.text('未读取'), findsNWidgets(2));
  });
}
