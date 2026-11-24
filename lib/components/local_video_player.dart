import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:chewie/chewie.dart';
// 复用 Chewie 的默认控件、显隐状态。
// ignore: implementation_imports
import 'package:chewie/src/helpers/adaptive_controls.dart';
// ignore: implementation_imports
import 'package:chewie/src/notifiers/player_notifier.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../engine/download_wrapper_binding.dart';
import '../utils/app_colors.dart';

class LocalVideoPlayer extends StatefulWidget {
  const LocalVideoPlayer({super.key, required this.file, this.taskId});

  final TaskFile file;
  final String? taskId;

  /// 从下载任务和目录浏览共用的播放入口打开本地文件或 BT 代理。
  static Future<String?> open(BuildContext context, TaskFile file, {TaskKey? taskKey}) async {
    if (!Platform.isIOS && !Platform.isAndroid) return '此平台暂不支持视频播放';
    if (file.totalSize <= 0) return '视频文件为空';
    final bool partial = (taskKey != null || file.taskId != null) && (file.totalDone ?? 0) < file.totalSize;
    if (partial) {
      if (taskKey?.keyType != kKeyTypeBt || file.fileIndex < 0 || file.prioritize == 0 || file.fullPath.isEmpty) {
        return '请先将文件加入下载';
      }
      final String id = taskKey!.naturalKey;
      await Navigator.of(context).push<void>(
        CupertinoPageRoute<void>(
          builder: (_) => LocalVideoPlayer(file: file, taskId: id),
        ),
      );
      return null;
    }
    if (file.fullPath.isEmpty || !await File(file.fullPath).exists()) return '找不到已下载的视频文件';
    if (!context.mounted) return null;
    await Navigator.of(context).push<void>(CupertinoPageRoute<void>(builder: (_) => LocalVideoPlayer(file: file)));
    return null;
  }

  @override
  State<LocalVideoPlayer> createState() => _LocalVideoPlayerState();
}

class _LocalVideoPlayerState extends State<LocalVideoPlayer> {
  VideoPlayerController? _video;
  ChewieController? _chewie;
  bool _proxyStarted = false;
  bool _leaving = false;
  double _previousVolume = 0.5;
  Timer? _progressTimer;
  int _lastSavedPositionMs = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final VideoPlayerController video;
      if (widget.taskId case final String taskId) {
        final Uri? source = DownloadWrapperBinding.startPlaybackProxy(taskId, widget.file.fileIndex);
        if (source == null) {
          setState(() => _error = '无法启动播放代理，请更新下载引擎');
          return;
        }
        _proxyStarted = true;
        video = VideoPlayerController.networkUrl(source);
      } else {
        final source = DownloadWrapperBinding.startFilePlaybackProxy(widget.file.fullPath);
        _proxyStarted = source != null;
        video = source == null
            ? VideoPlayerController.file(File(widget.file.fullPath))
            : VideoPlayerController.networkUrl(source);
      }
      _video = video;
      await video.initialize().timeout(const Duration(seconds: 45));
      if (!mounted) return;
      video.addListener(_handlePlaybackError);
      final savedPosition = widget.file.playbackPositionMs;
      if (savedPosition > 0 && savedPosition < video.value.duration.inMilliseconds) {
        // 完整看过的视频从头播放。未完成的影片尝试恢复到上次的位置。
        try {
          await video.seekTo(Duration(milliseconds: savedPosition)).timeout(const Duration(seconds: 5));
          _lastSavedPositionMs = savedPosition;
        } catch (error) {
          debugPrint('恢复播放位置失败 $error');
        }
      }
      if (!mounted) return;
      final ChewieController controller = ChewieController(
        videoPlayerController: video,
        autoPlay: true,
        allowFullScreen: false,
        allowMuting: false,
        useRootNavigator: false,
        showControlsOnInitialize: false,
        customControls: Builder(builder: _buildControls),
      );
      setState(() => _chewie = controller);
      _progressTimer = Timer.periodic(const Duration(seconds: 5), (_) => _savePlaybackProgress());
      // 等 Chewie 挂载并注册监听后，再触发真正的全屏路由。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _chewie == controller && ModalRoute.of(context)?.isCurrent == true) {
          controller.enterFullScreen();
        }
      });
    } catch (error) {
      debugPrint('视频初始化失败 $error');
      _stopProxy();
      if (mounted) setState(() => _error = '无法播放此视频');
    }
  }

  Widget _buildControls(BuildContext context) {
    final hidden = context.select<PlayerNotifier, bool>((notifier) => notifier.hideStuff);
    final playback = ChewieController.of(context).playback;
    return Stack(
      fit: StackFit.expand,
      children: [
        const AdaptiveControls(),
        PositionedDirectional(
          start: 5,
          end: 5,
          top: 5,
          child: IgnorePointer(
            ignoring: hidden,
            child: AnimatedOpacity(
              opacity: hidden ? 0 : 1,
              duration: const Duration(milliseconds: 300),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _roundControl(
                    icon: CupertinoIcons.back,
                    label: '返回',
                    onPressed: hidden ? null : () => _leavePlayback(context),
                  ),
                  AnimatedBuilder(
                    animation: playback,
                    builder: (context, _) {
                      final volume = playback.value.volume;
                      final muted = volume == 0;
                      return _roundControl(
                        icon: muted ? CupertinoIcons.volume_off : CupertinoIcons.volume_up,
                        label: muted ? '取消静音' : '静音',
                        onPressed: hidden
                            ? null
                            : () {
                                if (!muted) _previousVolume = volume;
                                unawaited(playback.setVolume(muted ? _previousVolume : 0));
                              },
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _roundControl({required IconData icon, required String label, required VoidCallback? onPressed}) {
    const buttonSize = 42.0;
    return SizedBox.square(
      dimension: buttonSize,
      child: ClipOval(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10),
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size.square(buttonSize),
            color: AppColors.mediaControlSurface,
            foregroundColor: AppColors.mediaControlForeground,
            onPressed: onPressed,
            child: Icon(icon, size: 28, semanticLabel: label),
          ),
        ),
      ),
    );
  }

  Future<void> _leavePlayback(BuildContext controlsContext) async {
    final playerRoute = ModalRoute.of(context);
    final controlsRoute = ModalRoute.of(controlsContext);
    if (_leaving || playerRoute == null || controlsRoute?.isCurrent != true) return;

    _leaving = true;
    _savePlaybackProgress();
    final navigator = Navigator.of(context);
    if (controlsRoute != playerRoute && controlsRoute != null) {
      // 先让 Chewie 结束全屏路由并恢复系统界面，再关闭播放页。
      navigator.pop();
      await controlsRoute.completed;
    }
    if (mounted && playerRoute.isCurrent) navigator.pop();
    _leaving = false;
  }

  void _savePlaybackProgress() {
    final value = _video?.value;
    if (_chewie == null || value == null || !value.isInitialized || value.hasError) return;
    final duration = value.duration.inMilliseconds;
    if (duration <= 0) return;
    final position = value.position.inMilliseconds.clamp(0, duration);
    if (position == _lastSavedPositionMs) return;
    if (DownloadWrapperBinding.savePlaybackProgress(widget.file.fullPath, position, duration)) {
      _lastSavedPositionMs = position;
    }
  }

  void _handlePlaybackError() {
    if (_video?.value.hasError == true) _stopProxy();
  }

  void _stopProxy() {
    if (!_proxyStarted) return;
    _proxyStarted = false;
    DownloadWrapperBinding.stopPlaybackProxy();
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    _savePlaybackProgress();
    _chewie?.dispose();
    _video?.removeListener(_handlePlaybackError);
    unawaited(_video?.dispose());
    _stopProxy();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    backgroundColor: AppColors.mediaBackground,
    // 初始化完成后会移除导航栏，避免跨路由动画继续读取它的布局。
    navigationBar: _chewie == null
        ? CupertinoNavigationBar(transitionBetweenRoutes: false, middle: Text(widget.file.name, maxLines: 1))
        : null,
    child: PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _savePlaybackProgress();
      },
      child: SafeArea(
        child: Center(
          child: switch (_chewie) {
            final ChewieController controller => Chewie(controller: controller),
            null when _error != null => Text(_error!, style: const TextStyle(color: AppColors.mediaForeground)),
            null => const CupertinoActivityIndicator(color: AppColors.mediaForeground),
          },
        ),
      ),
    ),
  );
}
