import 'dart:io';

import 'package:chewie/chewie.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:video_player/video_player.dart';

import 'engine/download_task_handler.dart';
import 'playback/local_media_proxy.dart';
import 'task_manager.dart';

/// 视频播放器页面（基于 chewie + video_player）
///
/// 通过 taskId + fileIndex 定位文件，统一走本地 HTTP 代理播放：
/// - 已下载完成的文件：代理读取本地磁盘
/// - 下载中的文件：代理支持 Range 请求，实现边下边播
///
/// 说明：chewie 提供内建播放控件（播放/暂停/进度/全屏），
/// 当前为基础对接，后续按需再细化自定义 UI 与播放参数。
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
  VideoPlayerController? _videoController;
  ChewieController? _chewieController;
  String? _errorMessage;
  bool _loading = true;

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
        _fail('任务不存在');
        return;
      }

      // 2. 获取文件列表并定位目标文件
      final files = await DownloadTaskHandler.instance.getFileListWithFallback(
        task,
      );
      final matched = files.where((f) => f.index == widget.fileIndex).toList();
      if (matched.isEmpty) {
        _fail('文件索引无效');
        return;
      }

      // 3. 构造物理路径
      final filePath = '${task.effectiveDir}/${matched.first.name}';
      if (!File(filePath).existsSync()) {
        _fail('文件不存在：${matched.first.name}');
        return;
      }

      // 4. 启动本地代理并生成代理 URL（video_player 消费标准 HTTP，天然复用）
      await LocalMediaProxy.instance.start();
      final proxyUrl = LocalMediaProxy.instance.proxyUrl(filePath);

      // 5. 初始化底层播放器与 chewie 控制器
      final videoController = VideoPlayerController.networkUrl(
        Uri.parse(proxyUrl),
      );
      await videoController.initialize();

      final chewieController = ChewieController(
        videoPlayerController: videoController,
        autoPlay: true,
        looping: false,
        aspectRatio: videoController.value.aspectRatio,
      );

      if (!mounted) {
        chewieController.dispose();
        await videoController.dispose();
        return;
      }

      setState(() {
        _videoController = videoController;
        _chewieController = chewieController;
        _loading = false;
      });
    } catch (e) {
      _fail('播放失败：$e');
    }
  }

  /// 统一错误处理：释放已创建资源并置错误态
  void _fail(String message) {
    _chewieController?.dispose();
    _videoController?.dispose();
    _chewieController = null;
    _videoController = null;
    if (mounted) {
      setState(() {
        _errorMessage = message;
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _chewieController?.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: CupertinoColors.black,
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final secondaryLabelColor = CupertinoColors.secondaryLabel.resolveFrom(
      context,
    );
    final systemRedColor = CupertinoColors.systemRed.resolveFrom(context);
    // 错误状态
    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              CupertinoIcons.exclamationmark_circle,
              size: 64,
              color: systemRedColor,
            ),
            const SizedBox(height: 16),
            Text(
              _errorMessage!,
              style: TextStyle(color: secondaryLabelColor),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    // 播放器未就绪
    if (_loading || _chewieController == null) {
      return const Center(
        child: CupertinoActivityIndicator(color: CupertinoColors.white),
      );
    }

    // chewie 内建控件负责播放/暂停/进度/全屏
    return Center(
      child: AspectRatio(
        aspectRatio: _videoController!.value.aspectRatio,
        child: Chewie(controller: _chewieController!),
      ),
    );
  }
}
