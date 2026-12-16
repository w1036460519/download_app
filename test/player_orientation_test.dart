import 'package:download_app/components/player/player_orientation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final calls = <Object?>[];
  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') calls.add(call.arguments);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

  testWidgets('视频从横屏切回入口竖屏，返回时不再重复旋转', (tester) async {
    final player = PlayerOrientation(Orientation.portrait);
    await player.rotate(Orientation.landscape);
    await player.rotate(Orientation.portrait);
    await player.restore(Orientation.portrait);
    expect(calls.length, 2);
    expect(calls.last, ['DeviceOrientation.portraitUp']);
    await player.release();
    expect(calls.length, 2);
    expect(calls.last, ['DeviceOrientation.portraitUp']);
  });

  testWidgets('横屏退出等待竖屏布局，页面销毁后保持竖屏', (tester) async {
    final player = PlayerOrientation(Orientation.portrait);
    await player.rotate(Orientation.landscape);
    var done = false;
    final restore = player.restore(Orientation.landscape).then((_) => done = true);
    await tester.pump();
    expect(done, isFalse);
    expect(calls.last, ['DeviceOrientation.portraitUp']);
    player.onLayout(Orientation.portrait);
    await restore;
    expect(done, isTrue);
    await player.release();
    expect(calls.length, 2);
    expect(calls.last, ['DeviceOrientation.portraitUp']);
  });

  testWidgets('系统未旋转时仍可退出，旧页面不能解除新播放器的方向锁', (tester) async {
    final player = PlayerOrientation(Orientation.portrait);
    await player.rotate(Orientation.landscape);
    final restore = player.restore(Orientation.landscape);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await restore;
    final next = PlayerOrientation(Orientation.portrait);
    await next.rotate(Orientation.portrait);
    await player.release();
    expect(calls.last, ['DeviceOrientation.portraitUp']);
    await next.release();
  });

  testWidgets('横屏打开，竖屏播放后恢复横屏，退出不再请求自动旋转', (tester) async {
    final player = PlayerOrientation(Orientation.landscape);
    await player.rotate(Orientation.portrait);
    final restore = player.restore(Orientation.portrait);
    player.onLayout(Orientation.landscape);
    await restore;
    await player.release();
    expect(calls, [
      ['DeviceOrientation.portraitUp'],
      ['DeviceOrientation.landscapeLeft', 'DeviceOrientation.landscapeRight'],
    ]);
  });

  testWidgets('横屏打开并横屏退出，不额外请求方向', (tester) async {
    final player = PlayerOrientation(Orientation.landscape);
    await player.rotate(Orientation.landscape);
    await player.restore(Orientation.landscape);
    await player.release();
    expect(calls, [
      ['DeviceOrientation.landscapeLeft', 'DeviceOrientation.landscapeRight'],
    ]);
  });

  testWidgets('初始化期间未请求旋转就退出，保持入口方向', (tester) async {
    for (final initial in Orientation.values) {
      final player = PlayerOrientation(initial);
      await player.restore(initial);
      await player.release();
    }
    expect(calls, isEmpty);
  });

  testWidgets('横屏请求还未生效就返回，覆盖未完成的旋转', (tester) async {
    final player = PlayerOrientation(Orientation.portrait);
    await player.rotate(Orientation.landscape);
    await player.restore(Orientation.portrait);
    await player.release();
    expect(calls.length, 2);
    expect(calls.last, ['DeviceOrientation.portraitUp']);
  });

  testWidgets('横屏路由直接销毁时恢复竖屏', (tester) async {
    final player = PlayerOrientation(Orientation.portrait);
    await player.rotate(Orientation.landscape);
    await player.release();
    expect(calls.last, ['DeviceOrientation.portraitUp']);
  });
}
