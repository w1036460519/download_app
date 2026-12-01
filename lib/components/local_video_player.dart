import 'dart:async';
import 'dart:io';

import 'package:chewie/chewie.dart';
// Chewie 1.17.4 的内置控件使用这个通知器同步显隐。
// ignore: implementation_imports
import 'package:chewie/src/notifiers/player_notifier.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as material;
import 'package:flutter/services.dart';
// ignore: deprecated_member_use
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalMaterialLocalizations;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:provider/provider.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:video_player/video_player.dart';
import 'package:volume_controller/volume_controller.dart';

import '../engine/download_wrapper_binding.dart';
import '../utils/app_colors.dart';

class LocalVideoPlayer extends StatefulWidget {
  const LocalVideoPlayer({super.key, required this.file, required this.returnOrientation, this.taskId});

  // 临时验证直接读本地文件，切回 false 即恢复代理。
  static const _localPlaybackOnly = true;

  final TaskFile file;
  final String? taskId;
  final Orientation returnOrientation;

  static bool supportsFile(TaskFile file) {
    final name = file.name.toLowerCase();
    return !file.isDirectory && (name.endsWith('.mp4') || name.endsWith('.mp3'));
  }

  /// 从下载任务和目录浏览共用的播放入口打开本地文件或 BT 代理。
  static Future<String?> open(BuildContext context, TaskFile file, {TaskKey? taskKey}) async {
    if (!Platform.isIOS && !Platform.isAndroid) return '此平台暂不支持视频播放';
    if (!supportsFile(file)) return '仅支持播放 MP4 和 MP3 文件';
    if (file.totalSize <= 0) return '播放文件为空';
    final bool partial = (taskKey != null || file.taskId != null) && (file.totalDone ?? 0) < file.totalSize;
    if (partial) {
      if (taskKey?.keyType != kKeyTypeBt || file.fileIndex < 0 || file.prioritize == 0 || file.fullPath.isEmpty) {
        return '请先将文件加入下载';
      }
      if (_localPlaybackOnly && !await File(file.fullPath).exists()) return '本地文件尚未就绪';
      if (!context.mounted) return null;
      final String id = taskKey!.naturalKey;
      await _pushPlayer(context, file, taskId: id);
      return null;
    }
    if (file.fullPath.isEmpty || !await File(file.fullPath).exists()) return '找不到已下载的视频文件';
    if (!context.mounted) return null;
    await _pushPlayer(context, file);
    return null;
  }

  static Future<void> _pushPlayer(BuildContext context, TaskFile file, {String? taskId}) async {
    final returnOrientation = MediaQuery.orientationOf(context);
    await Navigator.of(context).push<void>(
      CupertinoPageRoute<void>(
        builder: (_) => LocalVideoPlayer(file: file, taskId: taskId, returnOrientation: returnOrientation),
      ),
    );
  }

  @override
  State<LocalVideoPlayer> createState() => _LocalVideoPlayerState();
}

class _LocalVideoPlayerState extends State<LocalVideoPlayer> {
  VideoPlayerController? _video;
  ChewieController? _chewie;
  Timer? _startupTimeout;
  Timer? _saveTimer;
  bool _proxyStarted = false;
  bool _changedOrientation = false;
  bool _brightnessChanged = false;
  int _lastSavedPositionMs = -1;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startupTimeout = Timer(const Duration(seconds: 45), () => _fail('视频加载超时'));
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _saveProgress());
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final file = widget.file;
      final taskId = widget.taskId;
      final source = LocalVideoPlayer._localPlaybackOnly
          ? null
          : taskId == null
          ? DownloadWrapperBinding.startFilePlaybackProxy(file.fullPath)
          : DownloadWrapperBinding.startPlaybackProxy(taskId, file.fileIndex);
      if (!LocalVideoPlayer._localPlaybackOnly && taskId != null && source == null) {
        _fail('无法启动播放代理，请检查下载任务后重试');
        return;
      }
      _proxyStarted = source != null;
      final video = source == null
          ? VideoPlayerController.file(File(file.fullPath))
          : VideoPlayerController.networkUrl(source);
      _video = video;
      video.addListener(_onVideoChanged);
      await video.initialize();
      if (!mounted || _error != null) return;
      final saved = file.playbackPositionMs;
      if (saved > 0 && saved < video.value.duration.inMilliseconds) {
        await video.seekTo(Duration(milliseconds: saved));
      }
      if (!mounted || _error != null) return;
      final size = video.value.size;
      final landscape = size.width > size.height;
      final orientation = landscape ? _landscape : _portrait;
      final chewie = ChewieController(
        videoPlayerController: video,
        allowMuting: false,
        allowFullScreen: false,
        allowPlaybackSpeedChanging: false,
        showOptions: false,
        customControls: _PlaybackGestures(
          video: video,
          onBrightnessChanged: () => _brightnessChanged = true,
          child: _ChewieControls(
            title: file.name,
            onBack: () => Navigator.maybePop(context),
            onRotate: (orientation) {
              _changedOrientation = true;
              unawaited(
                _runPlayerAction(
                  () => SystemChrome.setPreferredOrientations(
                    orientation == Orientation.landscape ? _landscape : _portrait,
                  ),
                ),
              );
            },
          ),
        ),
        playbackSpeeds: const [0.5, 1, 1.5, 2],
      );
      _startupTimeout?.cancel();
      setState(() => _chewie = chewie);
      if (size.width != size.height &&
          widget.returnOrientation != (landscape ? Orientation.landscape : Orientation.portrait)) {
        _changedOrientation = true;
        unawaited(_runPlayerAction(() => SystemChrome.setPreferredOrientations(orientation)));
      }
      await video.play();
    } catch (error) {
      _fail(_playbackError(error.toString()));
      debugPrint('Chewie 播放初始化失败：$error');
    }
  }

  static const _portrait = [DeviceOrientation.portraitUp];
  static const _landscape = [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight];

  String _playbackError(String description) {
    final message = description.toLowerCase();
    if (message.contains('decoder') || message.contains('decode') || message.contains('format_unsupported')) {
      return '当前设备无法解码此视频';
    }
    if (message.contains('not found') || message.contains('404')) return '找不到播放文件';
    if (message.contains('timeout') || message.contains('timed out')) return '视频加载超时';
    return '无法播放此文件';
  }

  void _onVideoChanged() {
    final value = _video?.value;
    if (value == null) return;
    if (value.errorDescription case final String error) {
      debugPrint('Chewie 播放失败：$error');
      _fail(_playbackError(error));
    } else if (value.isCompleted) {
      _saveProgress();
    }
  }

  void _saveProgress() {
    final value = _video?.value;
    if (value == null || !value.isInitialized) return;
    final duration = value.duration.inMilliseconds;
    final position = value.position.inMilliseconds.clamp(0, duration);
    if (duration > 0 &&
        position != _lastSavedPositionMs &&
        (position > 0 || _lastSavedPositionMs >= 0) &&
        DownloadWrapperBinding.savePlaybackProgress(widget.file.fullPath, position, duration)) {
      _lastSavedPositionMs = position;
    }
  }

  void _stopProxy() {
    if (!_proxyStarted) return;
    _proxyStarted = false;
    DownloadWrapperBinding.stopPlaybackProxy();
  }

  void _fail(String error) {
    if (!mounted || _error != null) return;
    _startupTimeout?.cancel();
    _saveProgress();
    setState(() => _error = error);
    final video = _video;
    if (video != null && video.value.isPlaying) unawaited(_runPlayerAction(video.pause));
    _stopProxy();
  }

  @override
  void dispose() {
    _startupTimeout?.cancel();
    _saveTimer?.cancel();
    _saveProgress();
    _chewie?.dispose();
    if (_video case final VideoPlayerController video) {
      video.removeListener(_onVideoChanged);
      unawaited(_runPlayerAction(video.dispose));
    }
    if (_changedOrientation) {
      unawaited(
        _runPlayerAction(() async {
          await SystemChrome.setPreferredOrientations(
            widget.returnOrientation == Orientation.landscape ? _landscape : _portrait,
          );
          await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        }),
      );
    }
    if (_brightnessChanged) {
      unawaited(_runPlayerAction(ScreenBrightness.instance.resetApplicationScreenBrightness));
    }
    _stopProxy();
    super.dispose();
  }

  Widget _playerTheme(BuildContext context, Widget child) => Localizations.override(
    context: context,
    locale: const Locale('zh', 'CN'),
    // ignore: deprecated_member_use
    delegates: const [GlobalMaterialLocalizations.delegate],
    child: material.Theme(data: material.ThemeData.dark(), child: child),
  );

  @override
  Widget build(BuildContext context) {
    final chewie = _chewie;
    final error = _error;
    if (chewie != null && error == null) {
      return _playerTheme(
        context,
        material.Material(
          color: AppColors.mediaBackground,
          child: SafeArea(child: Chewie(controller: chewie)),
        ),
      );
    }
    return GlassScaffold(
      backgroundColor: AppColors.mediaBackground,
      appBar: GlassAppBar(
        title: error == null ? null : const Text('播放失败', style: TextStyle(color: AppColors.mediaForeground)),
        leading: _playbackBackButton(() => Navigator.maybePop(context)),
      ),
      body: error == null
          ? const SizedBox.expand()
          : Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  error,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.mediaForeground),
                ),
              ),
            ),
    );
  }
}

Widget _playbackBackButton(VoidCallback onPressed) => GlassIconButton(
  quality: GlassQuality.standard,
  icon: const Icon(CupertinoIcons.back, color: AppColors.mediaForeground),
  semanticLabel: '返回',
  onPressed: onPressed,
);

class _ChewieControls extends StatefulWidget {
  const _ChewieControls({required this.title, required this.onBack, required this.onRotate});

  final String title;
  final VoidCallback onBack;
  final ValueChanged<Orientation> onRotate;

  @override
  State<_ChewieControls> createState() => _ChewieControlsState();
}

class _ChewieControlsState extends State<_ChewieControls> {
  bool _showSpeeds = false;

  @override
  Widget build(BuildContext context) {
    final hideControls = context.select((PlayerNotifier notifier) => notifier.hideStuff);
    final controller = ChewieController.of(context);
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    if (hideControls) _showSpeeds = false;
    final speedButtonBottom = Platform.isIOS ? 8.0 : 32.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (Platform.isIOS)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 52),
            child: CupertinoControls(
              backgroundColor: const Color.fromRGBO(41, 41, 41, 0.7),
              iconColor: const Color.fromARGB(255, 200, 200, 200),
              showPlayButton: controller.showPlayButton,
            ),
          )
        else
          MaterialControls(showPlayButton: controller.showPlayButton),
        PositionedDirectional(
          top: 8,
          start: 8,
          end: 8,
          child: IgnorePointer(
            ignoring: hideControls,
            child: ExcludeSemantics(
              excluding: hideControls,
              child: AnimatedOpacity(
                opacity: hideControls ? 0 : 1,
                duration: const Duration(milliseconds: 250),
                child: Row(
                  spacing: 8,
                  children: [
                    material.IconButton(
                      tooltip: '返回',
                      icon: const Icon(CupertinoIcons.back),
                      color: AppColors.mediaForeground,
                      style: material.IconButton.styleFrom(backgroundColor: const Color(0x66000000)),
                      onPressed: widget.onBack,
                    ),
                    Expanded(
                      child: IgnorePointer(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppColors.mediaForeground),
                        ),
                      ),
                    ),
                    material.IconButton(
                      tooltip: landscape ? '切换到竖屏' : '切换到横屏',
                      icon: Icon(
                        landscape ? material.Icons.stay_current_portrait : material.Icons.stay_current_landscape,
                      ),
                      color: AppColors.mediaForeground,
                      style: material.IconButton.styleFrom(backgroundColor: const Color(0x66000000)),
                      onPressed: () => widget.onRotate(landscape ? Orientation.portrait : Orientation.landscape),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (!hideControls)
          PositionedDirectional(
            end: 8,
            bottom: speedButtonBottom,
            child: material.TextButton(
              style: material.TextButton.styleFrom(
                foregroundColor: AppColors.mediaForeground,
                backgroundColor: const Color(0x99000000),
                minimumSize: const Size(44, 30),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                tapTargetSize: material.MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => setState(() => _showSpeeds = !_showSpeeds),
              child: const Text('倍速'),
            ),
          ),
        if (_showSpeeds)
          PositionedDirectional(
            end: 8,
            bottom: speedButtonBottom + 38,
            child: material.Material(
              color: const Color(0xE6262626),
              borderRadius: BorderRadius.circular(12),
              child: ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: controller.videoPlayerController,
                builder: (context, value, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final speed in controller.playbackSpeeds)
                      material.TextButton(
                        style: material.TextButton.styleFrom(
                          foregroundColor: AppColors.mediaForeground,
                          backgroundColor: speed == value.playbackSpeed ? const Color(0x33FFFFFF) : null,
                          minimumSize: const Size(44, 36),
                          tapTargetSize: material.MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        onPressed: () {
                          setState(() => _showSpeeds = false);
                          unawaited(_runPlayerAction(() => controller.videoPlayerController.setPlaybackSpeed(speed)));
                        },
                        child: Semantics(
                          selected: speed == value.playbackSpeed,
                          child: Text(
                            '${speed.toStringAsFixed(1)}×',
                            style: TextStyle(fontWeight: speed == value.playbackSpeed ? FontWeight.w700 : null),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

Future<void> _runPlayerAction(Future<void> Function() action) async {
  try {
    await action();
  } catch (error) {
    debugPrint('播放器操作失败：$error');
  }
}

class _PlaybackGestures extends StatefulWidget {
  const _PlaybackGestures({required this.video, required this.onBrightnessChanged, required this.child});

  final VideoPlayerController video;
  final VoidCallback onBrightnessChanged;
  final Widget child;

  @override
  State<_PlaybackGestures> createState() => _PlaybackGesturesState();
}

class _PlaybackGesturesState extends State<_PlaybackGestures> {
  double? _seekMs;
  double? _level;
  double _levelDelta = 0;
  int _levelGesture = 0;
  bool _brightness = false;
  double? _previousSpeed;

  void _startLevel(DragStartDetails details, double width) {
    final gesture = ++_levelGesture;
    _brightness = details.localPosition.dx < width / 2;
    _levelDelta = 0;
    unawaited(
      _runPlayerAction(() async {
        final level = await (_brightness
            ? ScreenBrightness.instance.application
            : VolumeController.instance.getVolume());
        if (!mounted || gesture != _levelGesture) return;
        setState(() => _level = level);
        if (_levelDelta != 0) _applyLevel();
      }),
    );
  }

  void _applyLevel() {
    final level = _level;
    if (level == null) return;
    final value = (level + _levelDelta).clamp(0.0, 1.0);
    _levelDelta = 0;
    setState(() => _level = value);
    if (_brightness) {
      widget.onBrightnessChanged();
      unawaited(_runPlayerAction(() => ScreenBrightness.instance.setApplicationScreenBrightness(value)));
    } else {
      final volume = VolumeController.instance;
      final showSystemUI = volume.showSystemUI;
      volume.showSystemUI = false;
      unawaited(_runPlayerAction(() => volume.setVolume(value)));
      volume.showSystemUI = showSystemUI;
    }
  }

  void _endLevel() {
    _levelGesture++;
    if (_level != null) setState(() => _level = null);
  }

  void _endSeek({required bool commit}) {
    final seek = _seekMs;
    if (seek == null) return;
    setState(() => _seekMs = null);
    if (commit) unawaited(_runPlayerAction(() => widget.video.seekTo(Duration(milliseconds: seek.round()))));
  }

  void _endHold({bool rebuilding = true}) {
    final speed = _previousSpeed;
    if (speed == null) return;
    _previousSpeed = null;
    final video = widget.video;
    unawaited(_runPlayerAction(() => video.setPlaybackSpeed(speed)));
    if (rebuilding) setState(() {});
  }

  void _afterGestureCancel(VoidCallback callback) {
    scheduleMicrotask(() {
      if (mounted) callback();
    });
  }

  @override
  void dispose() {
    _endHold(rebuilding: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final video = widget.video;
      final durationMs = video.value.duration.inMilliseconds;
      final seek = _seekMs;
      final level = _level;
      final String? indicator;
      if (seek != null) {
        final seconds = seek ~/ 1000;
        indicator = '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
      } else if (level != null) {
        indicator = '${_brightness ? '亮度' : '音量'} ${(level * 100).round()}%';
      } else {
        indicator = _previousSpeed == null ? null : '2.0×';
      }
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: durationMs <= 0
            ? null
            : (_) {
                setState(() => _seekMs = video.value.position.inMilliseconds.toDouble());
              },
        onHorizontalDragUpdate: durationMs <= 0
            ? null
            : (details) {
                if (_seekMs == null || constraints.maxWidth <= 0) return;
                setState(
                  () => _seekMs = (_seekMs! + details.delta.dx / constraints.maxWidth * 120000).clamp(
                    0.0,
                    durationMs.toDouble(),
                  ),
                );
              },
        onHorizontalDragEnd: (_) => _endSeek(commit: true),
        onHorizontalDragCancel: () => _afterGestureCancel(() => _endSeek(commit: false)),
        onVerticalDragStart: (details) => _startLevel(details, constraints.maxWidth),
        onVerticalDragUpdate: (details) {
          if (constraints.maxHeight <= 0) return;
          _levelDelta -= details.delta.dy / constraints.maxHeight;
          _applyLevel();
        },
        onVerticalDragEnd: (_) => _endLevel(),
        onVerticalDragCancel: () => _afterGestureCancel(_endLevel),
        onLongPressStart: (_) {
          if (!video.value.isPlaying) return;
          setState(() => _previousSpeed = video.value.playbackSpeed);
          unawaited(_runPlayerAction(() => video.setPlaybackSpeed(2)));
        },
        onLongPressEnd: (_) => _endHold(),
        onLongPressCancel: () => _afterGestureCancel(_endHold),
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            if (indicator != null)
              IgnorePointer(
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Text(indicator, style: const TextStyle(color: AppColors.mediaForeground)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}
