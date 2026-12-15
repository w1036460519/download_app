import 'dart:async';

import 'package:video_player/video_player.dart';

import '../../log_manager.dart';

/// 每个播放页独占一个会话。切换、失败、退出都会使上一次加载的异步结果失效。
class PlayerSession {
  int _generation = 0;
  VideoPlayerController? _video;
  Future<void> _released = Future.value();

  VideoPlayerController? get video => _video;
  int get generation => _generation;
  Future<void> get released => _released;

  void attach(VideoPlayerController video) {
    assert(_video == null);
    _video = video;
  }

  void detach(void Function() listener) {
    _generation++;
    final old = _video;
    if (old == null) return;
    _video = null;
    old.removeListener(listener);
    _released = _stop(old);
  }

  // 超时只结束等待，原生释放仍会继续。旧控制器的异常不能阻塞后续播放。
  Future<void> _stop(VideoPlayerController old) async {
    if (old.value.isInitialized) {
      try {
        await old.pause().timeout(const Duration(milliseconds: 700));
      } catch (error) {
        LogManager.instance.w('[播放器] 退出暂停失败，尝试静音 $error');
        try {
          await old.setVolume(0).timeout(const Duration(milliseconds: 300));
        } catch (error) {
          LogManager.instance.w('[播放器] 静音失败 $error');
        }
      }
    }
    try {
      await old.dispose().timeout(const Duration(seconds: 2));
    } catch (error) {
      LogManager.instance.e('[播放器] 释放控制器失败或超时 $error');
    }
  }
}
