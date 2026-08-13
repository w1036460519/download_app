class VideoUtil {
  /// 常见视频文件扩展名（小写，不含点）
  static const Set<String> _videoExtensions = {
    'mp4',
    'mkv',
    'mov',
    'avi',
    'webm',
    'ts',
    'flv',
    'm4v',
    'wmv',
    'mpg',
    'mpeg',
    'm2ts',
    '3gp',
    'rmvb',
  };

  /// 按扩展名判定是否为视频文件
  ///
  /// [nameOrPath] 文件名或路径；无扩展名或非视频扩展名返回 false。
  static bool isVideo(String? nameOrPath) {
    if (nameOrPath == null || nameOrPath.trim().isEmpty) return false;
    final dot = nameOrPath.lastIndexOf('.');
    if (dot < 0 || dot == nameOrPath.length - 1) return false;
    final ext = nameOrPath.substring(dot + 1).toLowerCase();
    return _videoExtensions.contains(ext);
  }
}
