import 'dart:async';

import 'package:download_app/components/player/player_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';

class _Video extends Fake implements VideoPlayerController {
  _Video({this.initialized = true});
  final bool initialized;
  final calls = <String>[];
  final paused = Completer<void>();
  final disposed = Completer<void>();
  @override
  VideoPlayerValue get value => VideoPlayerValue(duration: const Duration(seconds: 10), isInitialized: initialized);
  @override
  void removeListener(void Function() listener) {
    calls.add('remove');
  }

  @override
  Future<void> pause() {
    calls.add('pause');
    return paused.future;
  }

  @override
  Future<void> setVolume(double volume) async {
    calls.add('volume $volume');
  }

  @override
  Future<void> dispose() {
    calls.add('dispose');
    return disposed.future;
  }
}

void main() {
  testWidgets('初始化中退出使加载结果失效，重复退出只释放一次', (tester) async {
    final old = _Video(initialized: false);
    final session = PlayerSession()..attach(old);
    final token = session.generation;
    session.detach(() {});
    session.detach(() {});
    expect(session.generation, isNot(token));
    expect(session.video, isNull);
    old.disposed.complete();
    await session.released;
    expect(old.calls, ['remove', 'dispose']);
  });
  testWidgets('暂停超时尝试静音，释放超时后仍可切换', (tester) async {
    final old = _Video();
    final session = PlayerSession()..attach(old);
    session.detach(() {});
    await tester.pump(const Duration(seconds: 3));
    await session.released;
    expect(old.calls, ['remove', 'pause', 'volume 0.0', 'dispose']);
    final next = _Video();
    session.attach(next);
    old.paused.complete();
    old.disposed.complete();
    await tester.pump();
    expect(session.video, same(next));
  });
}
