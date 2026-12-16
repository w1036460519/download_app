import 'package:download_app/components/zodiac_avatar.dart';
import 'package:download_app/utils/nickname_util.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';

void main() {
  test('十二生肖昵称与头像稳定对应，保留自定义昵称', () {
    expect(Zodiac.values.length, 12);
    for (final animal in Zodiac.values) {
      expect(Zodiac.forName('快乐的${animal.label}'), animal);
      final next = generateAnimalNickname(excluding: animal);
      expect(isGeneratedNickname(next), isTrue);
      expect(Zodiac.forName(next), isNot(animal));
    }
    expect(isGeneratedNickname('小明'), isFalse);
    expect(isGeneratedNickname('灵动的狐狸'), isTrue);
    final name = zodiacDisplayName('灵动的狐狸');
    expect(name, '灵动的${Zodiac.forName(name).label}');
  });
  testWidgets('切换页面时播放一轮，悬停和同页重建保持静止', (tester) async {
    await tester.runAsync(() async {
      for (final animal in Zodiac.values) {
        final composition = await AssetLottie('assets/zodiac/${animal.name}.json').load();
        expect(composition.getMarker('rest'), isNotNull, reason: animal.name);
      }
    });
    Future<void> showPage(int index) => tester.pumpWidget(
      CupertinoApp(
        home: Center(
          child: ZodiacAvatar(animal: Zodiac.dragon, size: 68, pageIndex: index),
        ),
      ),
    );
    await showPage(0);
    await tester.pumpAndSettle();
    final animation = tester.widget<LottieBuilder>(find.byType(LottieBuilder)).controller!;
    final still = animation.value;
    expect(still, greaterThan(0));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(ZodiacAvatar)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(animation.value, still);
    await showPage(0);
    expect(tester.binding.transientCallbackCount, 0);
    await showPage(1);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 300));
    expect(animation.value, isNot(still));
    await tester.pump(const Duration(seconds: 3));
    expect(animation.value, closeTo(still, .00001));
    expect(tester.binding.transientCallbackCount, 0);
  });
}
