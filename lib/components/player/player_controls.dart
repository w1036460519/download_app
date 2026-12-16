part of '../local_video_player.dart';

extension _PlayerControls on _LocalVideoPlayerState {
  Widget _controlsOverlay(VideoPlayerController? video, bool landscape) {
    return Stack(
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: _slidingControls(
            top: true,
            child: Row(
              children: [
                _iconButton(label: '返回', hitSize: 56, onPressed: _close, icon: const Icon(CupertinoIcons.back)),
                Expanded(child: Text(widget.files[_index].name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                _iconButton(
                  label: '更多',
                  hitSize: 56,
                  onPressed: () => _showPanel(_Panel.settings),
                  icon: const Icon(CupertinoIcons.ellipsis),
                ),
              ],
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: _slidingControls(
            top: false,
            child: video == null || !_ready
                ? _bottomRows(null, landscape, playing: false, duration: Duration.zero)
                : ValueListenableBuilder(
                    valueListenable: _playback,
                    builder: (_, state, _) =>
                        _bottomRows(video, landscape, playing: state.playing, duration: state.duration),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _slidingControls({required bool top, required Widget child}) {
    const duration = Duration(milliseconds: 220);
    return IgnorePointer(
      ignoring: !_controls,
      child: ExcludeSemantics(
        excluding: !_controls,
        child: AnimatedSlide(
          offset: _controls ? Offset.zero : Offset(0, top ? -1 : 1),
          duration: duration,
          curve: Curves.easeInOutCubic,
          child: AnimatedOpacity(
            opacity: _controls ? 1 : 0,
            duration: duration,
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: top ? Alignment.topCenter : Alignment.bottomCenter,
                          end: top ? Alignment.bottomCenter : Alignment.topCenter,
                          colors: const [Color(0xE0000000), Color(0x99000000), CupertinoColors.transparent],
                        ),
                      ),
                    ),
                  ),
                ),
                SafeArea(top: top, bottom: !top, minimum: const EdgeInsets.symmetric(horizontal: 8), child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bottomRows(
    VideoPlayerController? video,
    bool landscape, {
    required bool playing,
    required Duration duration,
  }) {
    final seekable = _ready && duration.inMilliseconds > 0;
    final targetOrientation = landscape ? Orientation.portrait : Orientation.landscape;
    final rotation = _iconButton(
      label: landscape ? '切换到竖屏' : '切换到横屏',
      onPressed: _ready
          ? () {
              _scheduleControls();
              unawaited(_orientation.rotate(targetOrientation));
            }
          : null,
      icon: MediaRotationIcon(
        target: targetOrientation,
        size: 24,
        color: _ready ? CupertinoColors.white : CupertinoColors.systemGrey,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _iconButton(
              label: '倒退 10 秒',
              onPressed: seekable ? () => _skip(-10) : null,
              icon: const Icon(CupertinoIcons.gobackward_10, size: 30),
            ),
            _iconButton(
              label: '快进 10 秒',
              onPressed: seekable ? () => _skip(10) : null,
              icon: const Icon(CupertinoIcons.goforward_10, size: 30),
            ),
          ],
        ),
        // 隐藏时保留滑出动画的当前画面，停止响应每次位置与缓冲区更新。
        ListenableBuilder(
          listenable: Listenable.merge(_controls && video != null ? [video, _seekMs] : const []),
          child: rotation,
          builder: (_, button) => _timeline(video?.value ?? const VideoPlayerValue.uninitialized(), button!),
        ),
        Row(
          children: [
            _iconButton(
              label: playing ? '暂停' : '继续',
              onPressed: _ready ? _togglePlayback : null,
              icon: Icon(playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill),
            ),
            _iconButton(
              label: '下一个',
              onPressed: _index + 1 < widget.files.length ? () => _load(_index + 1) : null,
              icon: const Icon(CupertinoIcons.forward_end_fill),
            ),
            const Spacer(),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              foregroundColor: CupertinoColors.white,
              onPressed: () => _showPanel(_Panel.playlist),
              child: const Text('播放列表'),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              foregroundColor: CupertinoColors.white,
              onPressed: () => _showPanel(_Panel.speed),
              child: Text(_speed == 1 ? '倍速' : '${_speed.toStringAsFixed(1)}x', textAlign: TextAlign.center),
            ),
          ],
        ),
      ],
    );
  }

  Widget _timeline(VideoPlayerValue value, Widget rotation) {
    const timeStyle = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
    final hourDigits = value.duration.inHours == 0 ? 0 : value.duration.inHours.toString().length;
    final durationMs = value.duration.inMilliseconds.toDouble();
    final seekable = _ready && durationMs > 0;
    final position = (_seekMs.value ?? value.position.inMilliseconds.toDouble()).clamp(0.0, durationMs);
    final buffered = value.buffered.fold<double>(0, (end, range) {
      if (range.start.inMilliseconds > position || range.end.inMilliseconds < position) return end;
      return math.max(end, range.end.inMilliseconds.toDouble());
    });

    return Row(
      children: [
        Text(
          _time(Duration(milliseconds: position.round()), hourDigits: hourDigits),
          style: timeStyle,
        ),
        Expanded(
          child: SizedBox(
            height: 44,
            child: _slider(
              Slider(
                value: seekable ? position / durationMs : 0,
                secondaryTrackValue: seekable ? buffered.clamp(position, durationMs) / durationMs : null,
                semanticFormatterCallback: (fraction) => _time(Duration(milliseconds: (fraction * durationMs).round())),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                onChangeStart: seekable
                    ? (_) {
                        _seekGesture++;
                        _hideTimer?.cancel();
                      }
                    : null,
                onChanged: seekable ? (fraction) => _seekMs.value = fraction * durationMs : null,
                onChangeEnd: seekable
                    ? (fraction) {
                        _seekMs.value = fraction * durationMs;
                        _finishSeek(commit: true);
                      }
                    : null,
              ),
            ),
          ),
        ),
        Text(_time(value.duration, hourDigits: hourDigits), style: timeStyle),
        rotation,
      ],
    );
  }

  Widget _iconButton({
    required String label,
    required Widget icon,
    required VoidCallback? onPressed,
    double hitSize = 48,
  }) => Semantics(
    label: label,
    child: CupertinoButton(
      minimumSize: Size.square(hitSize),
      padding: EdgeInsets.zero,
      foregroundColor: CupertinoColors.white,
      onPressed: onPressed,
      child: ExcludeSemantics(child: icon),
    ),
  );

  // CupertinoSlider cannot show a buffered segment or customize the thumb size.
  Widget _slider(Slider slider) {
    final accent = AppColors(context).action;
    return Material(
      type: MaterialType.transparency,
      child: SliderTheme(
        data: SliderThemeData(
          trackShape: const RectangularSliderTrackShape(),
          trackHeight: 4,
          activeTrackColor: accent,
          secondaryActiveTrackColor: const Color(0xFF858585),
          inactiveTrackColor: const Color(0xFF474747),
          thumbColor: accent,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5, disabledThumbRadius: 5),
          thumbSize: const WidgetStatePropertyAll(Size.square(10)),
        ),
        child: slider,
      ),
    );
  }
}
