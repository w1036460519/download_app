import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:super_player/super_player.dart';

import 'engine/magnet/magnet_task_handler.dart';
import 'playback/local_media_proxy.dart';
import 'task_manager.dart';

/// 视频播放器页面（基于腾讯云 super_player）
///
/// 通过 taskId + fileIndex 定位文件，统一走本地 HTTP 代理播放：
/// - 已下载完成的文件：代理读取本地磁盘
/// - 下载中的文件：代理支持 Range 请求，实现边下边播
///
/// 仅支持 Android / iOS 平台。
class VideoPlayerPage extends StatefulWidget {
  /// 任务 ID
  final String taskId;

  /// 文件在任务文件列表中的索引
  final int fileIndex;

  /// 展示标题
  final String title;

  const VideoPlayerPage({
    super.key,
    required this.taskId,
    required this.fileIndex,
    required this.title,
  });

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  TXVodPlayerController? _controller;
  String? _errorMessage;
  String? _proxyUrl;
  bool _isPlaying = false;
  double _currentPosition = 0;
  double _duration = 0;
  bool _isDragging = false;

  StreamSubscription<TXPlayerState?>? _stateSub;
  StreamSubscription<Map<dynamic, dynamic>>? _eventSub;

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  /// 解析文件路径并启动播放
  Future<void> _initPlayer() async {
    try {
      // 1. 查找任务
      final task = TaskManager.instance.byNaturalKey(widget.taskId);
      if (task == null) {
        setState(() => _errorMessage = '任务不存在');
        return;
      }

      // 2. 获取文件列表并定位目标文件
      final files = await MagnetTaskHandler.instance.getFileListWithFallback(
        task,
      );
      final file = files.where((f) => f.index == widget.fileIndex).toList();
      if (file.isEmpty) {
        setState(() => _errorMessage = '文件索引无效');
        return;
      }

      // 3. 构造物理路径
      final filePath = '${task.effectiveDir}/${file.first.name}';
      if (!File(filePath).existsSync()) {
        setState(() => _errorMessage = '文件不存在：${file.first.name}');
        return;
      }

      // 4. 启动本地代理并生成代理 URL
      await LocalMediaProxy.instance.start();
      final proxyUrl = LocalMediaProxy.instance.proxyUrl(filePath);

      // 5. 创建播放器
      final controller = TXVodPlayerController();
      _controller = controller;
      _proxyUrl = proxyUrl;

      if (!mounted) return;

      // 6. 触发重建以渲染 TXPlayerVideo
      setState(() {});
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = '播放失败：$e');
      }
    }
  }

  /// TXPlayerVideo 渲染就绪后绑定并起播
  void _onViewCreated(int viewId) async {
    final controller = _controller;
    final url = _proxyUrl;
    if (controller == null || url == null) return;

    // 配置进度回调间隔 200ms
    final config = FTXVodPlayConfig();
    config.progressInterval = 200;
    await controller.setConfig(config);

    // 监听播放状态
    _stateSub = controller.onPlayerState.listen((state) {
      if (!mounted) return;
      setState(() {
        _isPlaying = state == TXPlayerState.playing;
      });
    });

    // 监听播放事件（进度、时长）
    _eventSub = controller.onPlayerEventBroadcast.listen((event) {
      if (!mounted) return;
      final eventId = event['event'];
      if (eventId == TXVodPlayEvent.PLAY_EVT_PLAY_PROGRESS) {
        if (!_isDragging) {
          final progress = (event[TXVodPlayEvent.EVT_PLAY_PROGRESS] ?? 0)
              .toDouble();
          final duration = (event[TXVodPlayEvent.EVT_PLAY_DURATION] ?? 0)
              .toDouble();
          setState(() {
            _currentPosition = progress;
            _duration = duration;
          });
        }
      }
    });

    await controller.setPlayerView(viewId);
    await controller.setRenderMode(FTXPlayerRenderMode.ADJUST_RESOLUTION);
    await controller.startVodPlay(url);
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _eventSub?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  /// 格式化时间为 mm:ss 或 hh:mm:ss
  String _formatTime(double seconds) {
    final s = seconds.toInt();
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:'
          '${m.toString().padLeft(2, '0')}:'
          '${sec.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
  }

  /// 播放 / 暂停切换
  Future<void> _togglePlayPause() async {
    final controller = _controller;
    if (controller == null) return;
    if (_isPlaying) {
      await controller.pause();
    } else {
      await controller.resume();
    }
  }

  /// 进度条拖动结束定位
  Future<void> _onSeekEnd(double value) async {
    _isDragging = false;
    await _controller?.seek(value);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      backgroundColor: Colors.black,
      body: _buildBody(colorScheme),
    );
  }

  Widget _buildBody(ColorScheme colorScheme) {
    // 错误状态
    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: colorScheme.error),
            const SizedBox(height: 16),
            Text(
              _errorMessage!,
              style: TextStyle(color: colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    // 播放器未就绪
    if (_controller == null) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    return Column(
      children: [
        // 视频渲染区域
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: TXPlayerVideo(onRenderViewCreatedListener: _onViewCreated),
            ),
          ),
        ),
        // 底部控制栏
        _buildControlBar(colorScheme),
      ],
    );
  }

  /// 播放控制栏：进度条 + 时间 + 播放/暂停按钮
  Widget _buildControlBar(ColorScheme colorScheme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: Colors.black87,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 进度条
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: colorScheme.primary,
              inactiveTrackColor: Colors.white24,
              thumbColor: colorScheme.primary,
            ),
            child: Slider(
              value: _duration > 0
                  ? _currentPosition.clamp(0.0, _duration)
                  : 0.0,
              max: _duration > 0 ? _duration : 1.0,
              onChanged: (value) {
                _isDragging = true;
                setState(() => _currentPosition = value);
              },
              onChangeEnd: _onSeekEnd,
            ),
          ),
          // 时间标签 + 播放按钮
          Row(
            children: [
              Text(
                _formatTime(_currentPosition),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(width: 8),
              Text(
                _formatTime(_duration),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const Spacer(),
              IconButton(
                onPressed: _togglePlayPause,
                icon: Icon(
                  _isPlaying ? Icons.pause : Icons.play_arrow,
                  color: Colors.white,
                  size: 28,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
