import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/player/player_seek_slider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('进度条点按、滑块拖动和轨道拖动分别只提交一次，取消不定位', (tester) async {
    final ends = <bool>[];
    var starts = 0;
    var value = .2;
    await tester.pumpWidget(
      CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 244,
            child: StatefulBuilder(
              builder: (context, update) => PlayerSeekSlider(
                value: value,
                buffered: .8,
                enabled: true,
                accent: CupertinoColors.activeBlue,
                time: (v) => v.toString(),
                onStart: () => starts++,
                onChanged: (v) => update(() => value = v),
                onEnd: ends.add,
              ),
            ),
          ),
        ),
      ),
    );
    final slider = find.byType(CupertinoSlider);
    final center = tester.getCenter(slider);
    await tester.tapAt(center);
    await tester.pump();
    expect(value, closeTo(.5, .001));
    expect(ends, [true]);
    final thumb = await tester.startGesture(center);
    await thumb.moveBy(const Offset(25, 0));
    await thumb.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(value, greaterThan(.5));
    expect(ends, [true]);
    await thumb.up();
    await tester.pump();
    final track = await tester.startGesture(center - const Offset(95, 0));
    await track.moveBy(const Offset(35, 0));
    await track.moveBy(const Offset(20, 0));
    await track.up();
    await tester.pump();
    expect(value, closeTo(.3, .001));
    expect(ends, [true, true, true]);
    final cancel = await tester.startGesture(center + const Offset(90, 0));
    await cancel.moveBy(const Offset(-40, 0));
    await cancel.cancel();
    await tester.pump();
    expect(starts, 4);
    expect(ends, [true, true, true, false]);
  });
}
