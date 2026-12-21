import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/app_splash.dart';
import 'package:download_app/components/splash_artwork.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const home = Text('首页');
  final logo = find.byKey(const ValueKey('splash-logo'));
  SplashArtwork artwork(WidgetTester tester) => tester.widget<CustomPaint>(logo).painter! as SplashArtwork;

  Widget app({bool desktop = false, bool reduced = false, bool ready = true, Widget? page}) => CupertinoApp(
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: AppSplash(isDesktop: desktop, ready: ready && page != null, page: page ?? const SizedBox.shrink()),
      ),
    ),
  );

  testWidgets('初始化提前失败时仍播完动画，普通重试保留现有代理设置', (tester) async {
    final choices = <bool>[];
    await tester.pumpWidget(app(ready: false));
    await tester.pump();
    await tester.pump();
    await tester.pump(AppSplash.duration ~/ 2);
    await tester.pumpWidget(
      app(page: StartupFailure(proxyError: null, onRetry: ({required bool disableProxy}) => choices.add(disableProxy))),
    );
    expect(artwork(tester).progress, closeTo(.5, .01));
    expect(find.byType(StartupFailure), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('关闭代理并重试'), findsNothing);
    await tester.tap(find.text('下载器初始化失败，点击重试'));
    expect(choices, [false]);
  });

  testWidgets('无效代理只在用户明确选择后关闭，失败页无需 Navigator', (tester) async {
    final choices = <bool>[];
    await tester.pumpWidget(
      CupertinoApp(
        builder: (_, _) => StartupFailure(
          proxyError: '保存的代理类型无法识别',
          onRetry: ({required bool disableProxy}) => choices.add(disableProxy),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Navigator), findsNothing);
    expect(find.text('保存的代理类型无法识别'), findsOneWidget);
    expect(choices, isEmpty);
    await tester.tap(find.text('保留代理并重试'));
    expect(choices, [false]);
    await tester.tap(find.text('关闭代理并重试'));
    expect(choices, [false, true]);
  });

  for (final desktop in [false, true]) {
    testWidgets('${desktop ? '桌面' : '手机'}开屏画布居中且无文字，快速初始化仍播满 1.5 秒', (tester) async {
      await tester.pumpWidget(app(desktop: desktop));
      await tester.pump();
      await tester.pump();
      expect(tester.getSize(logo), Size.square(desktop ? 384 : 320));
      expect(tester.getCenter(logo), tester.getCenter(find.byType(AppSplash)));
      expect(find.descendant(of: find.byType(AppSplash), matching: find.byType(Text)), findsNothing);

      const expectedDuration = Duration(milliseconds: 1500);
      final elapsed = expectedDuration ~/ 4;
      await tester.pump(elapsed);
      expect(artwork(tester).isDesktop, desktop);
      expect(artwork(tester).progress, closeTo(.25, .01));
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var taps = 0;
      final page = Focus(
        focusNode: focus,
        child: GestureDetector(
          onTap: () => taps++,
          child: const Center(child: home),
        ),
      );
      await tester.pumpWidget(app(desktop: desktop, page: page));
      final title = find.text('首页', skipOffstage: false);
      expect(title, findsNothing);
      final center = tester.getCenter(logo);

      expect(artwork(tester).progress, closeTo(.25, .01));

      Future<void> expectBlocked() async {
        expect(logo, findsOneWidget);
        if (focus.context != null) expect(focus.canRequestFocus, isFalse);
        expect(find.semantics.byLabel('首页'), findsNothing);
        await tester.tapAt(center);
        expect(taps, 0);
      }

      await tester.pump(expectedDuration - elapsed - const Duration(milliseconds: 1));
      await tester.pump();
      expect(artwork(tester).progress, lessThan(1));
      await expectBlocked();
      await tester.pump(const Duration(milliseconds: 2));
      expect(artwork(tester).progress, 1);
      expect(title, findsNothing);
      await tester.pump();
      final mountedTitle = tester.element(title);
      expect(tester.getCenter(title), center);
      await tester.pump(const Duration(milliseconds: 175));
      await expectBlocked();
      await tester.pump(const Duration(milliseconds: 6));
      await tester.pump();
      expect(logo, findsNothing);
      expect(tester.element(title), same(mountedTitle));
      expect(focus.canRequestFocus, isTrue);
      expect(find.semantics.byLabel('首页'), findsOne);
      await tester.tapAt(center);
      expect(taps, 1);
    });
  }

  testWidgets('动画和慢初始化均结束后才挂载首页，淡出后保持同一棵树', (tester) async {
    await tester.pumpWidget(app(page: home, ready: false));
    final title = find.text('首页');
    expect(title, findsNothing);
    expect(artwork(tester).progress, 0);
    await tester.pump(const Duration(milliseconds: 300));
    expect(title, findsNothing);
    expect(artwork(tester).progress, 0);
    await tester.pump();
    await tester.pump(AppSplash.duration ~/ 2);
    expect(artwork(tester).progress, closeTo(.5, .01));
    await tester.pumpAndSettle();
    expect(artwork(tester).progress, 1);
    expect(find.semantics.byLabel('首页'), findsNothing);
    expect(title, findsNothing);
    await tester.pumpWidget(app(page: home));
    final mountedTitle = tester.element(title);
    expect(logo, findsOneWidget);
    await tester.pumpAndSettle();
    expect(logo, findsNothing);
    expect(tester.element(title), same(mountedTitle));
    expect(find.semantics.byLabel('首页'), findsOne);
  });

  testWidgets('慢启动停在最后一帧，桌面窗口调整大小不重播', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app(desktop: true));
    await tester.pump();
    await tester.pump();
    await tester.pump(AppSplash.duration);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    expect(artwork(tester).progress, 1);
    expect(find.byType(Text), findsNothing);
    await tester.binding.setSurfaceSize(const Size(180, 120));
    await tester.pump();
    expect(tester.getTopLeft(logo).dy, greaterThanOrEqualTo(-0.01));
    expect(tester.getBottomRight(logo).dy, lessThanOrEqualTo(120.01));
    expect(tester.getCenter(logo), const Offset(90, 60));
    await tester.binding.setSurfaceSize(const Size(1120, 720));
    await tester.pump();
    expect(tester.getCenter(logo), const Offset(560, 360));
    expect(artwork(tester).progress, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(app(desktop: true, page: home));
    expect(find.text('首页'), findsOneWidget);
    expect(logo, findsOneWidget);
    expect(find.semantics.byLabel('首页'), findsNothing);
    await tester.pumpAndSettle();
    expect(logo, findsNothing);
    expect(find.semantics.byLabel('首页'), findsOne);
  });

  testWidgets('初始化失败可点击重试，新一轮初始化完成后进入首页', (tester) async {
    var attempt = 0;
    await tester.pumpWidget(
      CupertinoApp(
        home: StatefulBuilder(
          builder: (context, setState) => AppSplash(
            key: ValueKey(attempt),
            isDesktop: true,
            ready: true,
            page: attempt == 0
                ? CupertinoButton(onPressed: () => setState(() => attempt++), child: const Text('重试'))
                : home,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(logo, findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('首页'), findsOneWidget);
  });

  testWidgets('减少动态效果时跳过等待，进入首页后更改设置不重播', (tester) async {
    await tester.pumpWidget(app(page: home, reduced: true));
    expect(find.text('首页'), findsOneWidget);
    await tester.pumpWidget(app(page: home));
    expect(logo, findsNothing);
  });

  testWidgets('桌面初始化中开启减少动态效果，静止等待首页就绪', (tester) async {
    await tester.pumpWidget(app(desktop: true));
    await tester.pump();
    await tester.pump();
    await tester.pump(AppSplash.duration ~/ 4);
    await tester.pumpWidget(app(desktop: true, reduced: true, page: home, ready: false));
    expect(find.semantics.byLabel('首页'), findsNothing);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(logo, findsOneWidget);
    expect(artwork(tester).progress, 1);
    await tester.pumpWidget(app(desktop: true, reduced: true, page: home));
    await tester.pumpAndSettle();
    expect(logo, findsNothing);
    expect(find.text('首页'), findsOneWidget);
  });
}
