import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../playback_history.dart';
import '../engine/download_engine_binding.dart';
import '../local_store.dart';
import '../log_manager.dart';
import 'media_rotation_icon.dart';
import 'viewer/viewer_system_bars.dart';
import 'player/player_level_slider.dart';
import 'player/player_orientation.dart';
import 'player/player_session.dart';
import 'player/player_seek_slider.dart';
import '../utils/app_colors.dart';

part 'player/player_controls.dart';

part 'player/player_panel.dart';

part 'player/player_gestures.dart';

enum _Panel { playlist, speed, settings }

class LocalVideoPlayer extends StatefulWidget {
  const LocalVideoPlayer._({
    required this.files,
    required this.initialIndex,
    required this.taskKeys,
    required this.initialOrientation,
  });

  final Orientation initialOrientation;

  final List<TaskFile> files;
  final int initialIndex;
  final List<TaskKey?> taskKeys;

  static bool get available =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  static bool supportsFile(TaskFile file) {
    final name = file.name.toLowerCase();
    return available && !file.isDirectory && file.selected != false && (name.endsWith('.mp4') || name.endsWith('.mp3'));
  }

  static Future<String?> open(
    BuildContext context,
    TaskFile file, {
    Iterable<TaskFile> playlist = const [],
    TaskKey? Function(TaskFile)? taskKeyFor,
  }) async {
    if (!available) return '此平台暂不支持视频播放';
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
    final taskKeys = [for (final item in files) taskKeyFor?.call(item) ?? item.taskKey];
    // 路由的 builder 会随旋转重新构建，必须在 push 前记录入口方向。
    final initialOrientation = MediaQuery.orientationOf(context);
    await Navigator.of(context).push<void>(
      CupertinoPageRoute<void>(
        builder: (_) => LocalVideoPlayer._(
          files: files,
          initialIndex: index,
          taskKeys: taskKeys,
          initialOrientation: initialOrientation,
        ),
      ),
    );
    return null;
  }

  @override
  State<LocalVideoPlayer> createState() => _LocalVideoPlayerState();
}

class _LocalVideoPlayerState extends State<LocalVideoPlayer> with WidgetsBindingObserver {
  static const _levels = MethodChannel('leopard/player_levels');
  static const _speeds = [0.5, 1.0, 1.5, 2.0];
  static const _androidFasterSpeeds = [2.5, 3.0];
  static const _panelDelay = Duration(seconds: 6);

  late int _index = widget.initialIndex;
  final _session = PlayerSession();
  VideoPlayerController? get _video => _session.video;
  int get _request => _session.generation;
  late final _orientation = PlayerOrientation(widget.initialOrientation);
  Future<void> _levelWrite = Future<void>.value();
  Timer? _saveTimer;
  Timer? _hideTimer;
  Timer? _panelTimer;
  Timer? _levelTimer;
  int _speedChange = 0;
  int _seekGesture = 0;
  int _levelRevision = 0;
  LocalStore? _store;
  bool _autoPlayNext = true;
  bool _savingAutoPlay = false;
  bool _autoPlaySaveFailed = false;
  bool _ready = false;
  bool _completionHandled = false;
  bool _closing = false;
  bool _allowPop = false;
  bool _controls = true;
  bool _brightnessChanged = false;
  bool _holdSpeed = false;
  String? _error;
  _Panel? _panel;
  _Panel _panelContent = _Panel.playlist;
  double _speed = 1;
  final _brightness = ValueNotifier(0.5);
  final _volume = ValueNotifier(!kIsWeb && Platform.isIOS ? 1.0 : 0.5);
  final _playback = ValueNotifier((playing: false, duration: Duration.zero));
  final _buffering = ValueNotifier(false);
  final _seekMs = ValueNotifier<double?>(null);
  bool _horizontalSeeking = false;
  bool? _brightnessGesture;
  final _gestureLabel = ValueNotifier<String?>(null);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _saveProgress());
    unawaited(_load(_index, adaptOrientation: true));
    unawaited(_readLevels());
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

  Future<void> _readLevels() => _run(() async {
    final revision = _levelRevision;
    final brightness = await _levels.invokeMethod<double>('brightness');
    final volume = !kIsWeb && Platform.isAndroid ? await _levels.invokeMethod<double>('volume') : null;
    if (!mounted || _closing || revision != _levelRevision) return;
    if (brightness != null) _brightness.value = brightness.clamp(0.0, 1.0);
    if (volume != null) _volume.value = volume.clamp(0.0, 1.0);
  });

  bool _current(int request) => mounted && !_closing && request == _request;

  Future<void> _load(int index, {bool adaptOrientation = false}) async {
    if (_closing) return;
    _saveProgress();
    _detachVideo();
    final request = _request;
    setState(() {
      _index = index;
      _ready = false;
      _completionHandled = false;
      _error = null;
      _seekMs.value = null;
      _holdSpeed = false;
      _gestureLabel.value = null;
      _controls = true;
    });
    _hideTimer?.cancel();

    try {
      if (_store == null) await _loadAutoPlaySetting();
      await _session.released;
      if (!_current(request)) return;
      final file = widget.files[index];
      final taskKey = widget.taskKeys[index];
      if (file.totalSize <= 0 && taskKey == null) {
        _fail('播放文件为空');
        return;
      }
      final url = DownloadEngineBinding.media(taskKey, file.fileIndex);
      if (url == null && (taskKey != null || file.taskId != null)) {
        _fail('任务播放服务暂不可用');
        return;
      }
      if (url == null && (kIsWeb || file.fullPath.isEmpty || !await File(file.fullPath).exists())) {
        if (_current(request)) _fail('本地文件尚未就绪');
        return;
      }
      if (!_current(request)) return;
      final video = url == null
          ? VideoPlayerController.file(File(file.fullPath))
          : VideoPlayerController.networkUrl(url);
      _session.attach(video);
      await video.initialize().timeout(const Duration(seconds: 45));
      if (!_current(request)) return;

      final saved = PlaybackHistory.instance.resumeMs(file.fullPath, file.totalSize);
      if (saved > 0 && saved < video.value.duration.inMilliseconds) {
        await _run(() => video.seekTo(Duration(milliseconds: saved)).timeout(const Duration(seconds: 5)));
      }
      if (!_current(request)) return;
      if (adaptOrientation && video.value.size.width != video.value.size.height) {
        final size = video.value.size;
        final orientation = size.width > size.height ? Orientation.landscape : Orientation.portrait;
        await _orientation.rotate(orientation);
      }
      if (!_current(request)) return;

      // iOS 仅调节播放器音量，换片时在出声前继承上一次的设置。
      if (!kIsWeb && Platform.isIOS && _volume.value != 1) {
        await _run(() => video.setVolume(_volume.value));
        if (!_current(request)) return;
      }
      video.addListener(_videoChanged);
      _updateIndicators(video.value);
      setState(() => _ready = true);
      await _play(video);
      if (_current(request)) _scheduleControls();
    } catch (error) {
      if (_current(request)) _fail(_playbackError(error), cause: error);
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
    final file = widget.files[_index];
    if (file.totalDone != null && file.totalDone! < file.totalSize) {
      return '文件尚未下载完整，当前无法播放';
    }
    return '无法播放此文件，文件可能损坏或格式不受支持';
  }

  // 仅在播放状态或时长改变时通知底栏，常规位置更新由进度条自己监听。
  void _updateIndicators(VideoPlayerValue value) {
    _playback.value = (playing: value.isPlaying, duration: value.duration);
    _buffering.value = value.isBuffering;
  }

  void _videoChanged() {
    final value = _video?.value;
    if (value == null || _closing) return;
    _updateIndicators(value);
    if (value.errorDescription case final String error) {
      final request = _request;
      scheduleMicrotask(() {
        if (_current(request)) _fail(_playbackError(error), cause: error);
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

  void _fail(String message, {Object? cause}) {
    final file = widget.files[_index];
    LogManager.instance.e(
      '[播放器] 文件=${file.name} 字节=${file.totalDone}/${file.totalSize} '
      '阶段=${_ready ? "播放" : "加载"} $message 原因=${cause ?? message}',
    );
    _saveProgress();
    _detachVideo();
    _hideTimer?.cancel();
    setState(() {
      _error = message;
      _ready = false;
      _controls = true;
      _seekMs.value = null;
      _gestureLabel.value = null;
    });
  }

  void _saveProgress({bool explicitSeek = false}) {
    final value = _video?.value;
    if (!_ready || value == null || value.hasError) return;
    final duration = value.duration.inMilliseconds;
    final position = value.isCompleted ? duration : value.position.inMilliseconds.clamp(0, duration);
    // 续播定位失败或刚打开就退出时，不用初始零值覆盖历史。
    if (position == 0 && !explicitSeek) return;
    final file = widget.files[_index];
    unawaited(PlaybackHistory.instance.save(file.fullPath, file.totalSize, position, duration));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _saveProgress();
  }

  void _detachVideo() {
    _speedChange++;
    _horizontalSeeking = false;
    _brightnessGesture = null;
    _holdSpeed = false;
    _session.detach(_videoChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _orientation.onLayout(MediaQuery.orientationOf(context));
  }

  Future<void> _close() async {
    if (_closing) return;
    if (_panel != null) {
      _hidePanel();
      return;
    }
    final waitForRelease = _video == null || _video!.value.isInitialized;
    _closing = true;
    _cancelTimers();
    _saveProgress();
    _detachVideo();
    setState(() {});
    // 尚未开始播放的加载请求已失效，返回不需要等待原生初始化。
    await _run(() async {
      await Future.wait<void>([
        if (waitForRelease) _session.released,
        _orientation.restore(MediaQuery.orientationOf(context)),
        _restoreBrightness(),
      ]).timeout(const Duration(seconds: 4));
    });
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
    WidgetsBinding.instance.removeObserver(this);
    _cancelTimers();
    _saveProgress();
    _detachVideo();
    unawaited(_orientation.release());
    _closing = true;
    unawaited(_restoreBrightness());
    _brightness.dispose();
    _volume.dispose();
    _playback.dispose();
    _buffering.dispose();
    _seekMs.dispose();
    _gestureLabel.dispose();
    super.dispose();
  }

  Future<void> _restoreBrightness() async {
    if (!_brightnessChanged) return;
    _brightnessChanged = false;
    await _run(
      () => _levelWrite
          .then((_) => _levels.invokeMethod<void>('resetBrightness'))
          .timeout(const Duration(milliseconds: 500)),
    );
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      LogManager.instance.w('[播放器] 操作失败 $error');
    }
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    _scheduleControls();
  }

  void _scheduleControls() {
    _hideTimer?.cancel();
    if (_panel != null || _seekMs.value != null || _gestureLabel.value != null || !(_video?.value.isPlaying ?? false)) {
      return;
    }
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && !_closing && (_video?.value.isPlaying ?? false)) setState(() => _controls = false);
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
    if (_panel != null) _panelTimer = Timer(_panelDelay, _hidePanel);
  }

  void _hidePanel() {
    _panelTimer?.cancel();
    if (!mounted || _closing || _panel == null) return;
    setState(() => _panel = null);
    _scheduleControls();
  }

  void _setLevel(bool brightness, double value) {
    _levelRevision++;
    if (brightness) {
      _brightness.value = value;
      _brightnessChanged = true;
    } else {
      _volume.value = value;
    }
    _levelTimer ??= Timer(const Duration(milliseconds: 40), () => _writeLevel(brightness));
  }

  void _writeLevel(bool brightness) {
    _levelTimer?.cancel();
    _levelTimer = null;
    _levelWrite = _levelWrite.then(
      (_) => _run(() async {
        if (_closing) return;
        if (brightness) {
          await _levels.invokeMethod<void>('setBrightness', _brightness.value);
        } else if (!kIsWeb && Platform.isAndroid) {
          await _levels.invokeMethod<void>('setVolume', _volume.value);
        } else if (_video?.value.isInitialized ?? false) {
          await _video!.setVolume(_volume.value);
        }
      }),
    );
  }

  Future<void> _seek(double milliseconds) async {
    final video = _video;
    if (!_ready || _closing || video == null) return;
    final target = milliseconds.clamp(0, video.value.duration.inMilliseconds);
    await _run(() async {
      await video.seekTo(Duration(milliseconds: target.round())).timeout(const Duration(seconds: 5));
      if (video == _video && !video.value.isPlaying) _saveProgress(explicitSeek: true);
    });
  }

  Future<void> _finishSeek({required bool commit}) async {
    final request = _request;
    final gesture = _seekGesture;
    final target = _seekMs.value;
    if (commit && target != null) await _seek(target);
    if (!_current(request) || gesture != _seekGesture) return;
    _seekMs.value = null;
    _scheduleControls();
  }

  void _skip(int seconds) {
    unawaited(_seek((_video?.value.position.inMilliseconds ?? 0) + seconds * 1000.0));
    _scheduleControls();
  }

  Future<void> _togglePlayback() async {
    final video = _video;
    if (!_ready || _closing || video == null) return;
    if (video.value.isPlaying) {
      await _run(video.pause);
      if (_video == video) _saveProgress();
    } else {
      try {
        await _play(video);
      } catch (error) {
        if (_video == video && mounted && !_closing) _fail(_playbackError(error), cause: error);
      }
    }
    if (_video == video && mounted && !_closing) _scheduleControls();
  }

  // 部分平台暂停时只缓存倍速，真正播放时才会校验。先以原速启动。
  Future<void> _play(VideoPlayerController video) async {
    if (video.value.playbackSpeed != 1) await video.setPlaybackSpeed(1);
    if (video != _video || _closing) return;
    await video.play();
    if (video == _video && !_closing && _speed != 1) await _applySpeed(_speed);
  }

  Future<void> _applySpeed(double speed) async {
    final video = _video;
    if (video == null || !_ready || _closing || !video.value.isPlaying) return;
    final change = ++_speedChange;
    try {
      await video.setPlaybackSpeed(speed);
    } catch (error) {
      if (!mounted || _closing || change != _speedChange) return;
      LogManager.instance.w('[播放器] 设置 ${speed}x 失败，恢复原速 $error');
      setState(() {
        _speed = 1;
        if (_holdSpeed) _gestureLabel.value = '1.0x';
      });
      await _run(() => video.setPlaybackSpeed(1));
    }
  }

  void _setSpeed(double speed) {
    setState(() => _speed = speed);
    unawaited(_applySpeed(speed));
    _hidePanel();
  }

  void _endHold() {
    if (!_holdSpeed || _closing) return;
    setState(() {
      _holdSpeed = false;
      _gestureLabel.value = null;
    });
    unawaited(_applySpeed(_speed));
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
    final page = PopScope<void>(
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
                        if (_ready && video != null)
                          Center(
                            child: AspectRatio(
                              // 视频尺寸不可用时以 16:9 布局。
                              aspectRatio: video.value.size.isFinite && !video.value.size.isEmpty
                                  ? video.value.aspectRatio
                                  : 16 / 9,
                              child: VideoPlayer(video),
                            ),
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
                          ValueListenableBuilder<bool>(
                            valueListenable: _buffering,
                            builder: (_, buffering, indicator) => buffering
                                ? ValueListenableBuilder<double?>(
                                    valueListenable: _seekMs,
                                    builder: (_, seek, _) => seek == null ? indicator! : const SizedBox.shrink(),
                                  )
                                : const SizedBox.shrink(),
                            child: IgnorePointer(
                              child: Center(
                                child: Semantics(label: '正在缓冲', child: const CupertinoActivityIndicator(radius: 12)),
                              ),
                            ),
                          ),
                        _controlsOverlay(video, landscape),
                        ValueListenableBuilder<String?>(
                          valueListenable: _gestureLabel,
                          builder: (_, label, _) => label == null
                              ? const SizedBox.shrink()
                              : IgnorePointer(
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
                        ),
                        _panelOverlay(constraints, landscape),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return page;
    // 依据实际窗口方向，避免系统拒绝旋转时误隐藏状态栏。
    return ViewerSystemBars.video(fullscreen: landscape && !_closing, child: page);
  }
}
