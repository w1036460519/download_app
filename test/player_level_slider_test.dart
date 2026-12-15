import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/player/player_level_slider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' show GlassSlider;

void main() {
  testWidgets('音量和亮度分别更新，连续调节音量时保留亮度滑块', (tester) async {
    final volume = ValueNotifier(.5);
    final brightness = ValueNotifier(.4);
    addTearDown(volume.dispose);
    addTearDown(brightness.dispose);
    Widget slider(String label, ValueNotifier<double> level) =>
        PlayerLevelSlider.listenable(label: label, level: level, onChanged: (v) => level.value = v, onEnd: () {});
    await tester.pumpWidget(
      CupertinoApp(
        home: Center(
          child: SizedBox(width: 240, child: Column(children: [slider('音量', volume), slider('亮度', brightness)])),
        ),
      ),
    );

    final sliders = find.byType(GlassSlider);
    final originalBrightness = tester.widget<GlassSlider>(sliders.last);
    await tester.tapAt(tester.getCenter(sliders.first) + const Offset(57, 12));
    await tester.pump();
    expect(volume.value, closeTo(.75, .01));
    for (final value in [.8, .85, .9]) {
      volume.value = value;
      await tester.pump();
      expect(tester.widget<GlassSlider>(sliders.first).value, value);
      expect(tester.widget<GlassSlider>(sliders.last), same(originalBrightness));
    }
    final currentVolume = tester.widget<GlassSlider>(sliders.first);
    brightness.value = .7;
    await tester.pump();
    expect(tester.widget<GlassSlider>(sliders.first), same(currentVolume));
    expect(tester.widget<GlassSlider>(sliders.last).value, .7);
  });

  testWidgets('点按和拖动只结束一次，滑轨上下可操作，手势取消不改变最后一次调节值', (tester) async {
    final changes = <double>[];
    var ends = 0;
    await tester.pumpWidget(
      CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 240,
            child: PlayerLevelSlider(label: '亮度', value: 0.5, onChanged: changes.add, onEnd: () => ends++),
          ),
        ),
      ),
    );
    final center = tester.getCenter(find.byType(PlayerLevelSlider));
    await tester.tapAt(center + const Offset(57, 12));
    await tester.pumpAndSettle();
    expect(changes.single, closeTo(.75, .01));
    expect(ends, 1);
    for (final y in [0.0, 12.0, -16.0]) {
      changes.clear();
      final drag = await tester.startGesture(center + Offset(0, y));
      await drag.moveBy(const Offset(-25, 0));
      await drag.moveBy(const Offset(-32, 0));
      await drag.up();
      await tester.pumpAndSettle();
      expect(changes, isNotEmpty, reason: '离滑轨中心 $y 时拖动');
      expect(changes.last, closeTo(.25, .01));
    }
    expect(ends, 4);
    final tap = await tester.startGesture(center);
    await tap.cancel();
    await tester.pumpAndSettle();
    expect(ends, 4);

    // 已识别为拖动后，Flutter 在取消时同样结束这次拖动，不能再写入新值。
    changes.clear();
    final cancelled = await tester.startGesture(center);
    await cancelled.moveBy(const Offset(30, 0));
    await cancelled.moveBy(const Offset(20, 0));
    final beforeCancel = [...changes];
    expect(beforeCancel, isNotEmpty);
    await cancelled.cancel();
    await tester.pumpAndSettle();
    expect(changes, beforeCancel);
    expect(ends, 5);
  });
}
