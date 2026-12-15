import 'package:download_app/playback_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('切换立即可读，重启后容器变化仍能续播，同名不同大小独立', () async {
    final h = PlaybackHistory();
    await h.initialize('/old/Documents');
    const path = '/old/Documents/download/movie.mp4';
    final write = h.save(path, 5, 30, 100);
    expect(h.lookup(path, 5)?.positionMs, 30);
    expect(h.resumeMs(path, 5), 30);
    await write;
    final fresh = PlaybackHistory();
    await fresh.initialize('/new/Documents');
    expect(fresh.lookup('/new/Documents/download/movie.mp4', 5), (positionMs: 30, durationMs: 100));
    expect(fresh.lookup('/new/Documents/download/movie.mp4', 6), isNull);
  });
  test('外部路径不随沙盒迁移，越界进度截断，重播可更新记录', () async {
    final h = PlaybackHistory();
    await h.initialize('/old');
    await h.save('/external/a', 1, 120, 100);
    await h.initialize('/new');
    expect(h.lookup('/external/a', 1)?.positionMs, 100);
    expect(h.resumeMs('/external/a', 1), 0);
    await h.save('/external/a', 1, 0, 100);
    expect(h.lookup('/external/a', 1)?.positionMs, 0);
  });
  test('损坏记录不阻止保存新进度', () async {
    SharedPreferences.setMockInitialValues({'playback_history_v1': '{'});
    final h = PlaybackHistory();
    await h.initialize('/doc');
    expect(h.resumeMs('/doc/a', 1), 0);
    await h.save('/doc/a', 1, 20, 100);
    await h.initialize('/doc');
    expect(h.resumeMs('/doc/a', 1), 20);
  });
}
