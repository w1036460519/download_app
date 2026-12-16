import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/viewer/viewer_system_bars.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('leopard/player_window');
  const page = ViewerSystemBars(fullscreen: true, child: SizedBox());
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets('Android 视频竖屏使用浅色图标，横屏只隐藏状态栏，退出恢复', (tester) async {
    final calls = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'setStatusBarHidden');
      calls.add(call.arguments as bool);
      return null;
    });
    Widget video(bool landscape) => ViewerSystemBars.video(fullscreen: landscape, child: const SizedBox.expand());
    await tester.pumpWidget(video(false));
    expect(calls, isEmpty);
    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
    );
    expect(region.value.statusBarIconBrightness, Brightness.light);
    expect(region.value.statusBarBrightness, Brightness.dark);
    await tester.pumpWidget(video(true));
    await tester.pumpWidget(video(false));
    await tester.pumpWidget(video(true));
    await tester.pumpWidget(const SizedBox());
    expect(calls, [true, false, true, false]);
  });

  testWidgets('iOS 视频横屏保留底部手势栏，竖屏恢复系统栏', (tester) async {
    final calls = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method.startsWith('SystemChrome.setEnabledSystemUI')) calls.add(call.arguments);
      return null;
    });
    await tester.pumpWidget(const ViewerSystemBars.video(fullscreen: true, child: SizedBox()));
    await tester.pumpWidget(const ViewerSystemBars.video(fullscreen: false, child: SizedBox()));
    expect(calls, [
      ['SystemUiOverlay.bottom'],
      'SystemUiMode.edgeToEdge',
    ]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('隐藏尚未响应时连续切换并返回，过期异常不再修改系统栏', (tester) async {
    final calls = <bool>[];
    final pending = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'setImageFullscreen');
      calls.add(call.arguments as bool);
      if (calls.length == 1) await pending.future;
      return null;
    });
    final visible = ValueNotifier(false);
    addTearDown(visible.dispose);
    await tester.pumpWidget(const CupertinoApp(home: SizedBox()));
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push<void>(
      CupertinoPageRoute(
        builder: (_) => ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (_, show, _) => ViewerSystemBars(fullscreen: !show, child: const SizedBox()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    visible.value = true;
    await tester.pump();
    visible.value = false;
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    pending.completeError(PlatformException(code: 'late'));
    await tester.pump(const Duration(seconds: 3));
    expect(calls, [true, false, true, false]);
  });

  testWidgets('弹窗覆盖全屏图片时恢复系统栏，关闭弹窗再隐藏', (tester) async {
    final calls = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.arguments as bool);
      return null;
    });
    await tester.pumpWidget(const CupertinoApp(home: page));
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      showCupertinoDialog<void>(
        context: tester.element(find.byType(ViewerSystemBars)),
        builder: (_) => const CupertinoAlertDialog(title: Text('提示')),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, [true, false]);
    nav.pop();
    await tester.pumpAndSettle();
    expect(calls, [true, false, true]);
    await tester.pumpWidget(const SizedBox());
    expect(calls.last, isFalse);
  });

  testWidgets('切后台恢复系统栏，返回全屏后重新隐藏，移除页面恢复失败只重试一次', (tester) async {
    final calls = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.arguments as bool);
      if (calls.length == 4) throw PlatformException(code: 'busy');
      return null;
    });
    await tester.pumpWidget(const CupertinoApp(home: page));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, [true, false, true, false, false]);
  });

  testWidgets('iOS 隐藏失败时恢复系统栏，退出不再保持全屏', (tester) async {
    final modes = <String>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
        modes.add(call.arguments as String);
        if (modes.length == 1) throw PlatformException(code: 'busy');
      }
      return null;
    });
    await tester.pumpWidget(const CupertinoApp(home: page));
    await tester.pump();
    expect(modes, ['SystemUiMode.immersiveSticky', 'SystemUiMode.edgeToEdge']);
    await tester.pumpWidget(const SizedBox());
    expect(modes.last, 'SystemUiMode.edgeToEdge');
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
