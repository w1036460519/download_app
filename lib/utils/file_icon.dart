import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as p;

/// 文件类型图标工具：根据文件路径或文件名返回对应的文件类型 SVG 图标。
class FileIcon {
  FileIcon._();

  /// 图标资源根目录
  static const String _assetDir = 'assets/file_icons';

  /// 扩展名 → 图标名（不含 .svg 后缀）映射
  static const Map<String, String> _extIconMap = {
    // 图片
    'jpg': 'image', 'jpeg': 'image', 'png': 'image', 'gif': 'image',
    'webp': 'image', 'bmp': 'image', 'svg': 'image', 'heic': 'image',
    'tiff': 'image', 'ico': 'image',
    // 视频
    'mp4': 'video', 'mkv': 'video', 'avi': 'video', 'mov': 'video',
    'flv': 'video', 'wmv': 'video', 'webm': 'video', 'm4v': 'video',
    'ts': 'video', 'rmvb': 'video', '3gp': 'video',
    // 音频
    'mp3': 'music', 'flac': 'music', 'wav': 'music', 'aac': 'music',
    'ogg': 'music', 'm4a': 'music', 'wma': 'music', 'ape': 'music',
    // 文本
    'txt': 'text', 'md': 'text', 'log': 'text', 'rtf': 'text',
    // PDF
    'pdf': 'pdf',
    // 文档演示
    'doc': 'presentation', 'docx': 'presentation', 'pages': 'presentation',
    'ppt': 'presentation', 'pptx': 'presentation', 'key': 'presentation',
    // 表格
    'xls': 'spreadsheet', 'xlsx': 'spreadsheet', 'csv': 'spreadsheet',
    'numbers': 'spreadsheet',
    // 压缩包
    'zip': 'archive', 'rar': 'archive', '7z': 'archive', 'tar': 'archive',
    'gz': 'archive', 'bz2': 'archive', 'xz': 'archive', 'dmg': 'archive',
    // 代码
    'dart': 'code', 'java': 'code', 'kt': 'code', 'swift': 'code',
    'c': 'code', 'cpp': 'code', 'h': 'code', 'hpp': 'code',
    'py': 'code', 'go': 'code', 'rs': 'code', 'js': 'code',
    'html': 'code', 'css': 'code', 'json': 'code', 'xml': 'code',
    'yaml': 'code', 'yml': 'code', 'sh': 'code', 'sql': 'code',
    // 字体
    'ttf': 'font', 'otf': 'font', 'woff': 'font', 'woff2': 'font',
    // 磁盘镜像
    'iso': 'iso', 'img': 'iso',
    // BT 种子
    'torrent': 'torrent',
    // 混合文件夹
    'app': 'app',
  };

  /// 根据文件路径或文件名解析文件类型，返回对应的图标资源路径。
  ///
  /// [pathOrName]：文件完整路径或纯文件名；无法识别扩展名时返回 unknown 图标。
  static String assetOf(String pathOrName) {
    final name = p.basename(pathOrName);
    // 无扩展名视为文件夹图标
    final ext = p.extension(name).replaceFirst('.', '').toLowerCase();
    if (ext.isEmpty) return '$_assetDir/folder.svg';
    final icon = _extIconMap[ext] ?? 'unknown';
    return '$_assetDir/$icon.svg';
  }

  /// 根据文件路径或文件名构建文件类型图标 Widget。
  ///
  /// [pathOrName]：文件完整路径或纯文件名。
  /// [size]：图标边长（逻辑像素），默认 40；图标保持原始宽高比，宽度不超过 [size]。
  static Widget of(String pathOrName, {double size = 40}) {
    return SvgPicture.asset(assetOf(pathOrName), width: size, height: size, fit: BoxFit.contain);
  }
}
