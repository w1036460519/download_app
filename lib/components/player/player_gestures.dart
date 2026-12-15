part of '../local_video_player.dart';

extension _PlayerGestures on _LocalVideoPlayerState {
  Widget _gestureSurface(BoxConstraints size) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (!_ready) return;
        _toggleControls();
      },
      onDoubleTap: _ready ? _togglePlayback : null,
      onHorizontalDragStart: !_ready
          ? null
          : (_) {
              _hideTimer?.cancel();
              _seekGesture++;
              _horizontalSeeking = true;
              _seekMs.value = _video!.value.position.inMilliseconds.toDouble();
            },
      onHorizontalDragUpdate: !_ready
          ? null
          : (details) {
              final seek = _seekMs.value;
              final video = _video;
              if (seek == null || video == null || size.maxWidth <= 0) return;
              final duration = video.value.duration.inMilliseconds.toDouble();
              final span = math.min(duration, 120000.0);
              _seekMs.value = (seek + details.delta.dx / size.maxWidth * span).clamp(0.0, duration);
              _gestureLabel.value = _time(Duration(milliseconds: _seekMs.value!.round()));
            },
      onHorizontalDragEnd: !_ready ? null : (_) => _endGestureSeek(commit: true),
      onHorizontalDragCancel: !_ready ? null : () => _afterCancel(() => _endGestureSeek(commit: false)),
      onVerticalDragStart: (details) {
        _hideTimer?.cancel();
        _brightnessGesture = details.localPosition.dx < size.maxWidth / 2;
      },
      onVerticalDragUpdate: (details) {
        final brightness = _brightnessGesture;
        if (brightness == null || size.maxHeight <= 0) return;
        final level = (brightness ? _brightness : _volume).value;
        final next = (level - details.delta.dy / size.maxHeight).clamp(0.0, 1.0);
        _setLevel(brightness, next);
        _gestureLabel.value = '${brightness ? '亮度' : '音量'} ${(next * 100).round()}%';
      },
      onVerticalDragEnd: (_) => _endLevelGesture(),
      onVerticalDragCancel: () => _afterCancel(_endLevelGesture),
      onLongPressStart: !_ready
          ? null
          : (_) {
              final video = _video;
              if (video == null || !video.value.isPlaying) return;
              _hideTimer?.cancel();
              _holdSpeed = true;
              _gestureLabel.value = '${math.max(2.0, _speed).toStringAsFixed(1)}x';
              unawaited(_applySpeed(math.max(2.0, _speed)));
            },
      onLongPressEnd: !_ready ? null : (_) => _endHold(),
      onLongPressCancel: !_ready ? null : () => _afterCancel(_endHold),
      child: const SizedBox.expand(),
    );
  }

  void _afterCancel(VoidCallback callback) {
    final request = _request;
    scheduleMicrotask(() {
      if (_current(request)) callback();
    });
  }

  void _endGestureSeek({required bool commit}) {
    if (!_horizontalSeeking) return;
    _horizontalSeeking = false;
    _gestureLabel.value = null;
    _finishSeek(commit: commit);
  }

  void _endLevelGesture() {
    final brightness = _brightnessGesture;
    _brightnessGesture = null;
    if (brightness == null) return;
    if (_levelTimer?.isActive ?? false) _writeLevel(brightness);
    _gestureLabel.value = null;
    _scheduleControls();
  }
}
