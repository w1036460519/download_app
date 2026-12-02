import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart'
    show
        Material,
        MaterialType,
        RectangularSliderTrackShape,
        RoundSliderThumbShape,
        Slider,
        SliderTheme,
        SliderThemeData;
import 'package:flutter/services.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:video_player/video_player.dart';
import 'package:volume_controller/volume_controller.dart';

import '../engine/download_wrapper_binding.dart';
import '../local_store.dart';
import '../utils/app_colors.dart';

enum _Panel { playlist, speed, settings }

class LocalVideoPlayer extends StatefulWidget {
  const LocalVideoPlayer._({
    required this.files,
    required this.initialIndex,
    required this.returnOrientation,
    required this.taskKeys,
  });

  final List<TaskFile> files;
  final int initialIndex;
  final Orientation returnOrientation;
  final List<TaskKey?> taskKeys;

  static bool supportsFile(TaskFile file) {
    final name = file.name.toLowerCase();
    return !file.isDirectory && (name.endsWith('.mp4') || name.endsWith('.mp3'));
  }

  static Future<String?> open(
    BuildContext context,
    TaskFile file, {
    Iterable<TaskFile> playlist = const [],
    TaskKey? Function(TaskFile)? taskKeyFor,
  }) async {
    if (!Platform.isIOS && !Platform.isAndroid) return '此平台暂不支持视频播放';
    if (!supportsFile(file)) return '仅支持播放 MP4 和 MP3 文件';
    final files = <TaskFile>[
      for (final item in playlist)
        if (supportsFile(item)) item,
    ];
    var index = files.indexWhere((item) => item.fullPath == file.fullPath);
    if (index < 0) {
      index = files.length;
      files.add(file);
    } else {
      files[index] = file;
    }
    final orientation = MediaQuery.orientationOf(context);
    final taskKeys = [for (final item in files) taskKeyFor?.call(item)];
    await Navigator.of(context).push<void>(
      CupertinoPageRoute<void>(
        builder: (_) =>
            LocalVideoPlayer._(files: files, initialIndex: index, returnOrientation: orientation, taskKeys: taskKeys),
      ),
    );
    return null;
  }

  @override
  State<LocalVideoPlayer> createState() => _LocalVideoPlayerState();
}

class _LocalVideoPlayerState extends State<LocalVideoPlayer> {
  static const _playerWindow = MethodChannel('leopard/player_window');
  static const _speeds = [0.5, 1.0, 1.5, 2.0];
  static const _androidFasterSpeeds = [2.5, 3.0];
  static const _panelDelay = Duration(seconds: 6);

  late int _index = widget.initialIndex;
  VideoPlayerController? _video;
  Future<void> _release = Future<void>.value();
  Future<void> _rotation = Future<void>.value();
  Future<void> _levelWrite = Future<void>.value();
  Timer? _saveTimer;
  Timer? _hideTimer;
  Timer? _panelTimer;
  Timer? _levelTimer;
  int _request = 0;
  int _seekGesture = 0;
  bool _releasingInitializedVideo = false;
  final Map<int, int> _savedPositions = {};
  int _levelRevision = 0;
  LocalStore? _store;
  bool _autoPlayNext = true;
  bool _savingAutoPlay = false;
  bool _autoPlaySaveFailed = false;
  bool _statusBarHidden = false;
  bool _ready = false;
  bool _completionHandled = false;
  bool _closing = false;
  bool _allowPop = false;
  bool _controls = true;
  bool _orientationChanged = false;
  bool _brightnessChanged = false;
  bool _draggingPanel = false;
  bool _holdSpeed = false;
  String? _error;
  _Panel? _panel;
  _Panel _panelContent = _Panel.playlist;
  double _speed = 1;
  double _brightness = 0.5;
  double _volume = 0.5;
  double? _seekMs;
  bool? _brightnessGesture;
  String? _gestureLabel;

  @override
  void initState() {
    super.initState();
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _saveProgress());
    unawaited(_load(_index, adaptOrientation: true));
    unawaited(_readLevels());
    if (Platform.isAndroid) {
      _statusBarHidden = true;
      unawaited(_setStatusBarHidden(true));
    }
  }

  Future<void> _loadAutoPlaySetting() => _run(() async {
    final store = await LocalStore.instance;
    if (!mounted || _closing) return;
    setState(() {
      _store = store;
      _autoPlayNext = store.getAutoPlayNextVideo();
    });
  });

  Future<void> _setAutoPlayNext(bool enabled) async {
    final store = _store;
    if (store == null || _savingAutoPlay) return;
    final previous = _autoPlayNext;
    setState(() {
      _autoPlayNext = enabled;
      _savingAutoPlay = true;
      _autoPlaySaveFailed = false;
    });
    _panelTimer?.cancel();
    bool saved = false;
    await _run(() async {
      saved = await store.setAutoPlayNextVideo(enabled);
    });
    if (!mounted || _closing) return;
    setState(() {
      _savingAutoPlay = false;
      if (!saved) _autoPlayNext = previous;
      _autoPlaySaveFailed = !saved;
    });
    _schedulePanel();
  }

  Future<void> _setStatusBarHidden(bool hidden) =>
      _run(() => _playerWindow.invokeMethod<void>('setStatusBarHidden', hidden));

  Future<void> _restoreStatusBar() async {
    if (!_statusBarHidden) return;
    _statusBarHidden = false;
    await _setStatusBarHidden(false);
  }

  Future<void> _readLevels() => _run(() async {
    final revision = _levelRevision;
    final brightness = await ScreenBrightness.instance.application;
    final volume = await VolumeController.instance.getVolume();
    if (!mounted || _closing || revision != _levelRevision) return;
    setState(() {
      _brightness = brightness.clamp(0.0, 1.0);
      _volume = volume.clamp(0.0, 1.0);
    });
  });

  bool _current(int request) => mounted && !_closing && request == _request;

  Future<void> _load(int index, {bool adaptOrientation = false}) async {
    if (_closing) return;
    final request = ++_request;
    _saveProgress();
    _detachVideo();
    setState(() {
      _index = index;
      _ready = false;
      _completionHandled = false;
      _error = null;
      _seekMs = null;
      _holdSpeed = false;
      _gestureLabel = null;
      _controls = true;
    });
    _hideTimer?.cancel();

    try {
      if (_store == null) await _loadAutoPlaySetting();
      await _release.timeout(const Duration(seconds: 8));
      if (!_current(request)) return;
      final file = widget.files[index];
      if (file.totalSize <= 0) {
        _fail('播放文件为空');
        return;
      }
      final taskKey = widget.taskKeys[index];
      final partial = (taskKey != null || file.taskId != null) && (file.totalDone ?? 0) < file.totalSize;
      if (partial && (taskKey?.keyType != kKeyTypeBt || file.fileIndex < 0 || file.prioritize == 0)) {
        _fail('请先将文件加入下载');
        return;
      }
      if (file.fullPath.isEmpty || !await File(file.fullPath).exists()) {
        if (_current(request)) _fail('本地文件尚未就绪');
        return;
      }
      if (!_current(request)) return;
      final video = VideoPlayerController.file(File(file.fullPath));
      _video = video;
      await video.initialize().timeout(const Duration(seconds: 45));
      if (!_current(request)) return;

      final saved = _savedPositions[index] ?? file.playbackPositionMs;
      if (saved > 0 && saved < video.value.duration.inMilliseconds) {
        await video.seekTo(Duration(milliseconds: saved));
      }
      if (!_current(request)) return;
      if (adaptOrientation && video.value.size.width != video.value.size.height) {
        final size = video.value.size;
        final orientation = size.width > size.height ? Orientation.landscape : Orientation.portrait;
        await _rotate(orientation);
      }
      if (!_current(request)) return;

      await video.setPreventsDisplaySleepDuringVideoPlayback(true);
      if (!_current(request)) return;
      while (video.value.playbackSpeed != _speed) {
        await video.setPlaybackSpeed(_speed);
        if (!_current(request)) return;
      }
      video.addListener(_videoChanged);
      setState(() => _ready = true);
      await video.play();
      if (_current(request)) _scheduleControls();
    } catch (error) {
      if (_current(request)) _fail(_playbackError(error));
    }
  }

  String _playbackError(Object error) {
    final message = error.toString().toLowerCase();
    if (message.contains('decoder') ||
        message.contains('decode') ||
        message.contains('mediacodec') ||
        message.contains('format_unsupported')) {
      return '当前设备无法解码此视频';
    }
    if (error is TimeoutException) return '视频加载超时';
    return '无法播放此文件，文件可能损坏或格式不受支持';
  }

  void _videoChanged() {
    final value = _video?.value;
    if (value == null || _closing) return;
    if (value.errorDescription case final String error) {
      final request = _request;
      scheduleMicrotask(() {
        if (_current(request)) _fail(_playbackError(error));
      });
    } else if (!value.isCompleted) {
      _completionHandled = false;
    } else if (!_completionHandled) {
      _completionHandled = true;
      _saveProgress();
      final request = _request;
      scheduleMicrotask(() {
        if (!_current(request) || !(_video?.value.isCompleted ?? false)) return;
        if (_autoPlayNext && _index + 1 < widget.files.length) {
          unawaited(_load(_index + 1));
        } else {
          setState(() => _controls = true);
          _hideTimer?.cancel();
        }
      });
    }
  }

  void _fail(String message) {
    ++_request;
    _saveProgress();
    _detachVideo();
    _hideTimer?.cancel();
    setState(() {
      _error = message;
      _ready = false;
      _controls = true;
      _seekMs = null;
      _gestureLabel = null;
    });
  }

  void _saveProgress() {
    final value = _video?.value;
    if (!_ready || value == null || value.hasError) return;
    final duration = value.duration.inMilliseconds;
    final position = value.isCompleted ? duration : value.position.inMilliseconds.clamp(0, duration);
    if (duration > 0 &&
        position != (_savedPositions[_index] ?? widget.files[_index].playbackPositionMs) &&
        DownloadWrapperBinding.savePlaybackProgress(widget.files[_index].fullPath, position, duration)) {
      _savedPositions[_index] = position;
    }
  }

  void _detachVideo() {
    final video = _video;
    if (video == null) return;
    _video = null;
    video.removeListener(_videoChanged);
    _releasingInitializedVideo = video.value.isInitialized;
    _release = _release.then(
      (_) => _run(() async {
        try {
          if (video.value.isPlaying) await video.pause().timeout(const Duration(milliseconds: 700));
        } finally {
          try {
            await video.dispose();
          } finally {
            _releasingInitializedVideo = false;
          }
        }
      }),
    );
  }

  Future<void> _rotate(Orientation orientation) {
    _orientationChanged = true;
    return _rotation = _rotation.then(
      (_) => _run(
        () => SystemChrome.setPreferredOrientations(
          orientation == Orientation.landscape
              ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
              : [DeviceOrientation.portraitUp],
        ),
      ),
    );
  }

  Future<void> _close() async {
    if (_closing) return;
    if (_panel != null) {
      _hidePanel();
      return;
    }
    final waitForRelease = _releasingInitializedVideo || (_video?.value.isInitialized ?? false);
    final view = View.of(context);
    _closing = true;
    ++_request;
    _cancelTimers();
    _saveProgress();
    _detachVideo();
    setState(() {});
    if (waitForRelease) {
      await _run(() => _release.timeout(const Duration(seconds: 2)));
    }
    if (_orientationChanged) {
      await _rotate(widget.returnOrientation);
      // Rotation requests can finish before the platform delivers window metrics.
      for (var i = 0; i < 12 && mounted; i++) {
        final size = view.physicalSize;
        if ((size.width > size.height) == (widget.returnOrientation == Orientation.landscape)) break;
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    }
    await _restoreStatusBar();
    await _restoreBrightness();
    if (!mounted) return;
    setState(() => _allowPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop();
  }

  void _cancelTimers() {
    _saveTimer?.cancel();
    _hideTimer?.cancel();
    _panelTimer?.cancel();
    _levelTimer?.cancel();
  }

  @override
  void dispose() {
    _cancelTimers();
    _saveProgress();
    _detachVideo();
    if (!_closing && _orientationChanged) unawaited(_rotate(widget.returnOrientation));
    _closing = true;
    unawaited(_restoreStatusBar());
    unawaited(_restoreBrightness());
    super.dispose();
  }

  Future<void> _restoreBrightness() async {
    if (!_brightnessChanged) return;
    _brightnessChanged = false;
    await _run(
      () => _levelWrite
          .then((_) => ScreenBrightness.instance.resetApplicationScreenBrightness())
          .timeout(const Duration(milliseconds: 500)),
    );
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      debugPrint('播放器操作失败：$error');
    }
  }

  void _scheduleControls() {
    _hideTimer?.cancel();
    if (_panel != null || _seekMs != null || _gestureLabel != null || !(_video?.value.isPlaying ?? false)) return;
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && !_closing) setState(() => _controls = false);
    });
  }

  void _showPanel(_Panel panel) {
    setState(() {
      _panel = panel;
      _panelContent = panel;
      _controls = true;
    });
    _hideTimer?.cancel();
    if (panel == _Panel.settings) unawaited(_readLevels());
    _schedulePanel();
  }

  void _schedulePanel() {
    _panelTimer?.cancel();
    if (!_draggingPanel && _panel != null) _panelTimer = Timer(_panelDelay, _hidePanel);
  }

  void _hidePanel() {
    _panelTimer?.cancel();
    if (!mounted || _closing || _panel == null) return;
    setState(() {
      _panel = null;
      _draggingPanel = false;
    });
    _scheduleControls();
  }

  void _setLevel(bool brightness, double value) {
    _levelRevision++;
    setState(() {
      if (brightness) {
        _brightness = value;
        _brightnessChanged = true;
      } else {
        _volume = value;
      }
    });
    _levelTimer ??= Timer(const Duration(milliseconds: 40), () => _writeLevel(brightness));
  }

  void _writeLevel(bool brightness) {
    _levelTimer?.cancel();
    _levelTimer = null;
    _levelWrite = _levelWrite.then(
      (_) => _run(() async {
        if (_closing) return;
        if (brightness) {
          await ScreenBrightness.instance.setApplicationScreenBrightness(_brightness);
        } else {
          final volume = VolumeController.instance;
          final showSystemUI = volume.showSystemUI;
          volume.showSystemUI = false;
          try {
            await volume.setVolume(_volume);
          } finally {
            volume.showSystemUI = showSystemUI;
          }
        }
      }),
    );
  }

  Future<void> _seek(double milliseconds) async {
    final video = _video;
    if (!_ready || _closing || video == null) return;
    final target = milliseconds.clamp(0, video.value.duration.inMilliseconds);
    await _run(() => video.seekTo(Duration(milliseconds: target.round())));
  }

  Future<void> _finishSeek({required bool commit}) async {
    final request = _request;
    final gesture = _seekGesture;
    final target = _seekMs;
    if (commit && target != null) await _seek(target);
    if (!_current(request) || gesture != _seekGesture) return;
    setState(() => _seekMs = null);
    _scheduleControls();
  }

  void _skip(int seconds) {
    unawaited(_seek((_video?.value.position.inMilliseconds ?? 0) + seconds * 1000.0));
    _scheduleControls();
  }

  Future<void> _togglePlayback() async {
    final video = _video;
    if (!_ready || _closing || video == null) return;
    await _run(video.value.isPlaying ? video.pause : video.play);
    if (mounted && !_closing) _scheduleControls();
  }

  void _setSpeed(double speed) {
    final video = _video;
    setState(() => _speed = speed);
    if (video != null && _ready) unawaited(_run(() => video.setPlaybackSpeed(speed)));
    _hidePanel();
  }

  void _endHold() {
    if (!_holdSpeed || _closing) return;
    final video = _video;
    setState(() {
      _holdSpeed = false;
      _gestureLabel = null;
    });
    if (video != null && _ready) unawaited(_run(() => video.setPlaybackSpeed(_speed)));
    _scheduleControls();
  }

  String _time(Duration duration, {int hourDigits = 0}) {
    String two(int value) => value.toString().padLeft(2, '0');
    final minutes = two(duration.inMinutes % 60);
    final seconds = two(duration.inSeconds % 60);
    if (hourDigits == 0 && duration.inHours == 0) return '$minutes:$seconds';
    final hours = duration.inHours.toString().padLeft(math.max(2, hourDigits), '0');
    return '$hours:$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final accent = AppColors(context).action;
    return PopScope<void>(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: CupertinoTheme(
        data: CupertinoThemeData(brightness: Brightness.dark, primaryColor: accent),
        child: CupertinoPageScaffold(
          backgroundColor: CupertinoColors.black,
          child: _closing
              ? const SizedBox.expand()
              : LayoutBuilder(
                  builder: (context, constraints) => DefaultTextStyle.merge(
                    style: const TextStyle(color: CupertinoColors.white),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_ready && video != null && video.value.size.isFinite && !video.value.size.isEmpty)
                          Center(
                            child: AspectRatio(aspectRatio: video.value.aspectRatio, child: VideoPlayer(video)),
                          ),
                        _gestureSurface(constraints),
                        if (!_ready || _error != null)
                          IgnorePointer(
                            child: Center(
                              child: _error == null
                                  ? Semantics(label: '正在加载视频', child: const CupertinoActivityIndicator(radius: 12))
                                  : Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 40),
                                      child: Text(_error!, textAlign: TextAlign.center),
                                    ),
                            ),
                          )
                        else
                          ValueListenableBuilder<VideoPlayerValue>(
                            valueListenable: video!,
                            builder: (_, value, _) => IgnorePointer(
                              child: value.isBuffering && _seekMs == null
                                  ? Center(
                                      child: Semantics(
                                        label: '正在缓冲',
                                        child: const CupertinoActivityIndicator(radius: 12),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ),
                        _controlsOverlay(video, landscape),
                        if (_gestureLabel case final String label)
                          IgnorePointer(
                            child: Center(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: const Color(0xDD000000),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Padding(padding: const EdgeInsets.all(12), child: Text(label)),
                              ),
                            ),
                          ),
                        _panelOverlay(constraints, landscape),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _gestureSurface(BoxConstraints size) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (!_ready) return;
        setState(() => _controls = !_controls);
        _scheduleControls();
      },
      onDoubleTap: _ready ? _togglePlayback : null,
      onHorizontalDragStart: !_ready
          ? null
          : (_) {
              _hideTimer?.cancel();
              _seekGesture++;
              setState(() => _seekMs = _video!.value.position.inMilliseconds.toDouble());
            },
      onHorizontalDragUpdate: !_ready
          ? null
          : (details) {
              final seek = _seekMs;
              final video = _video;
              if (seek == null || video == null || size.maxWidth <= 0) return;
              final duration = video.value.duration.inMilliseconds.toDouble();
              final span = math.min(duration, 120000.0);
              setState(() {
                _seekMs = (seek + details.delta.dx / size.maxWidth * span).clamp(0.0, duration);
                _gestureLabel = _time(Duration(milliseconds: _seekMs!.round()));
              });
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
        final level = brightness ? _brightness : _volume;
        final next = (level - details.delta.dy / size.maxHeight).clamp(0.0, 1.0);
        _setLevel(brightness, next);
        setState(() => _gestureLabel = '${brightness ? '亮度' : '音量'} ${(next * 100).round()}%');
      },
      onVerticalDragEnd: (_) => _endLevelGesture(),
      onVerticalDragCancel: () => _afterCancel(_endLevelGesture),
      onLongPressStart: !_ready
          ? null
          : (_) {
              final video = _video;
              if (video == null || !video.value.isPlaying) return;
              _hideTimer?.cancel();
              setState(() {
                _holdSpeed = true;
                _gestureLabel = '2.0x';
              });
              unawaited(_run(() => video.setPlaybackSpeed(2)));
            },
      onLongPressEnd: !_ready ? null : (_) => _endHold(),
      onLongPressCancel: !_ready ? null : () => _afterCancel(_endHold),
      child: const SizedBox.expand(),
    );
  }

  void _afterCancel(VoidCallback callback) {
    scheduleMicrotask(() {
      if (mounted && !_closing) callback();
    });
  }

  void _endGestureSeek({required bool commit}) {
    setState(() => _gestureLabel = null);
    _finishSeek(commit: commit);
  }

  void _endLevelGesture() {
    final brightness = _brightnessGesture;
    _brightnessGesture = null;
    if (brightness == null) return;
    if (_levelTimer?.isActive ?? false) _writeLevel(brightness);
    setState(() => _gestureLabel = null);
    _scheduleControls();
  }

  Widget _controlsOverlay(VideoPlayerController? video, bool landscape) {
    return Stack(
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: _slidingControls(
            top: true,
            child: Row(
              children: [
                _iconButton(label: '返回', onPressed: _close, icon: const Icon(CupertinoIcons.back)),
                Expanded(child: Text(widget.files[_index].name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                _iconButton(
                  label: '更多',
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
                ? _bottomRows(const VideoPlayerValue.uninitialized(), landscape)
                : ValueListenableBuilder<VideoPlayerValue>(
                    valueListenable: video,
                    builder: (_, value, _) => _bottomRows(value, landscape),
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

  Widget _bottomRows(VideoPlayerValue value, bool landscape) {
    const timeStyle = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
    final hourDigits = value.duration.inHours == 0 ? 0 : value.duration.inHours.toString().length;
    final durationMs = value.duration.inMilliseconds.toDouble();
    final seekable = _ready && durationMs > 0;
    final position = (_seekMs ?? value.position.inMilliseconds.toDouble()).clamp(0.0, durationMs);
    final buffered = value.buffered.fold<double>(0, (end, range) {
      if (range.start.inMilliseconds > position || range.end.inMilliseconds < position) return end;
      return math.max(end, range.end.inMilliseconds.toDouble());
    });

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _iconButton(
              label: '倒退 15 秒',
              onPressed: seekable ? () => _skip(-15) : null,
              icon: const Text('↶ 15', semanticsLabel: '倒退 15 秒'),
            ),
            _iconButton(
              label: '快进 15 秒',
              onPressed: seekable ? () => _skip(15) : null,
              icon: const Text('15 ↷', semanticsLabel: '快进 15 秒'),
            ),
          ],
        ),
        Row(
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
                    semanticFormatterCallback: (fraction) =>
                        _time(Duration(milliseconds: (fraction * durationMs).round())),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    onChangeStart: seekable
                        ? (_) {
                            _seekGesture++;
                            _hideTimer?.cancel();
                          }
                        : null,
                    onChanged: seekable ? (fraction) => setState(() => _seekMs = fraction * durationMs) : null,
                    onChangeEnd: seekable
                        ? (fraction) {
                            _seekMs = fraction * durationMs;
                            _finishSeek(commit: true);
                          }
                        : null,
                  ),
                ),
              ),
            ),
            Text(_time(value.duration, hourDigits: hourDigits), style: timeStyle),
            _iconButton(
              label: landscape ? '切换到竖屏' : '切换到横屏',
              onPressed: _ready
                  ? () {
                      _scheduleControls();
                      unawaited(_rotate(landscape ? Orientation.portrait : Orientation.landscape));
                    }
                  : null,
              icon: const Icon(CupertinoIcons.rotate_right),
            ),
          ],
        ),
        Row(
          children: [
            _iconButton(
              label: value.isPlaying ? '暂停' : '继续',
              onPressed: _ready ? _togglePlayback : null,
              icon: Icon(value.isPlaying ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill),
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

  Widget _panelOverlay(BoxConstraints constraints, bool landscape) {
    final visible = _panel != null;
    const duration = Duration(milliseconds: 220);
    final radius = Radius.circular(20);
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          ignoring: !visible,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _hidePanel,
            child: AnimatedContainer(
              duration: duration,
              color: visible ? const Color(0x73000000) : CupertinoColors.transparent,
            ),
          ),
        ),
        Align(
          alignment: landscape ? Alignment.centerRight : Alignment.bottomCenter,
          child: IgnorePointer(
            ignoring: !visible,
            child: ExcludeSemantics(
              excluding: !visible,
              child: AnimatedSlide(
                offset: visible ? Offset.zero : (landscape ? const Offset(1, 0) : const Offset(0, 1)),
                duration: duration,
                curve: Curves.easeOutCubic,
                child: SizedBox(
                  width: landscape ? constraints.maxWidth * 0.45 : constraints.maxWidth,
                  height: landscape ? constraints.maxHeight : constraints.maxHeight * 0.48,
                  child: ClipRRect(
                    borderRadius: landscape
                        ? BorderRadius.horizontal(left: radius)
                        : BorderRadius.vertical(top: radius),
                    clipBehavior: Clip.antiAlias,
                    child: ColoredBox(
                      color: const Color(0xE6202124),
                      child: SafeArea(
                        left: !landscape,
                        top: landscape,
                        child: Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: (_) => _panelTimer?.cancel(),
                          onPointerUp: (_) => _schedulePanel(),
                          onPointerCancel: (_) => _schedulePanel(),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Text(switch (_panelContent) {
                                      _Panel.playlist => '播放列表',
                                      _Panel.speed => '倍速',
                                      _Panel.settings => '更多',
                                    }, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                                  ),
                                  _iconButton(
                                    label: '关闭',
                                    onPressed: _hidePanel,
                                    icon: const Icon(CupertinoIcons.xmark),
                                  ),
                                ],
                              ),
                              Expanded(child: _buildPanelContent()),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPanelContent() => switch (_panelContent) {
    _Panel.playlist => ListView.builder(
      key: const PageStorageKey('player-playlist'),
      itemCount: widget.files.length,
      itemBuilder: (_, index) => CupertinoListTile(
        title: Text(
          widget.files[index].name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: _index == index ? AppColors(context).action : CupertinoColors.white),
        ),
        trailing: _index == index ? Icon(CupertinoIcons.play_fill, color: AppColors(context).action) : null,
        onTap: () {
          _hidePanel();
          if (_index != index || _error != null) unawaited(_load(index));
        },
      ),
    ),
    _Panel.speed => ListView(
      children: [
        for (final speed in [..._speeds, if (Platform.isAndroid) ..._androidFasterSpeeds])
          Semantics(
            selected: speed == _speed,
            child: CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              foregroundColor: speed == _speed ? AppColors(context).action : CupertinoColors.white,
              onPressed: () => _setSpeed(speed),
              child: SizedBox(
                width: 140,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Text('${speed.toStringAsFixed(1)}x'),
                    if (speed == _speed)
                      const PositionedDirectional(end: 0, child: Icon(CupertinoIcons.checkmark, size: 18)),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
    _Panel.settings => ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        _levelSlider('音量', CupertinoIcons.speaker_2, false, _volume),
        _levelSlider('亮度', CupertinoIcons.sun_max, true, _brightness),
        CupertinoListTile(
          padding: EdgeInsets.zero,
          title: const Text('自动播放下一个'),
          subtitle: _autoPlaySaveFailed ? const Text('设置保存失败') : null,
          trailing: Semantics(
            label: '自动播放下一个',
            child: CupertinoSwitch(
              value: _autoPlayNext,
              activeTrackColor: AppColors(context).action,
              onChanged: _store == null || _savingAutoPlay ? null : _setAutoPlayNext,
            ),
          ),
        ),
      ],
    ),
  };

  Widget _iconButton({required String label, required Widget icon, required VoidCallback? onPressed}) => Semantics(
    label: label,
    child: CupertinoButton(
      minimumSize: const Size.square(44),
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

  Widget _levelSlider(String label, IconData icon, bool brightness, double value) => Row(
    children: [
      Icon(icon, color: CupertinoColors.white),
      const SizedBox(width: 8),
      Text(label),
      Expanded(
        child: _slider(
          Slider(
            value: value,
            semanticFormatterCallback: (fraction) => '$label ${(fraction * 100).round()}%',
            onChangeStart: (_) {
              _draggingPanel = true;
              _panelTimer?.cancel();
            },
            onChanged: (value) => _setLevel(brightness, value),
            onChangeEnd: (_) {
              if (_levelTimer?.isActive ?? false) _writeLevel(brightness);
              _draggingPanel = false;
              _schedulePanel();
            },
          ),
        ),
      ),
    ],
  );
}
