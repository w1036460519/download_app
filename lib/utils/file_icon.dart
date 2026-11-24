import 'package:flutter/widgets.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:path/path.dart' as p;

import 'app_colors.dart';

/// 文件类型图标工具：根据文件路径或文件名返回对应的文件类型图标。
class FileIcon {
  FileIcon._();

  /// 扩展名 → 图标类别映射。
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
    'html': 'webpage', 'mhtml': 'webpage', 'css': 'code', 'json': 'code', 'xml': 'code',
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

  /// 返回图标类别，供不同的图标组件共用文件扩展名映射。
  static String kindOf(String pathOrName) {
    final String name = p.basename(pathOrName);
    final String ext = p.extension(name).replaceFirst('.', '').toLowerCase();
    return ext.isEmpty ? 'folder' : kindForExtension(ext);
  }

  static String kindForExtension(String extension) {
    final String ext = extension.startsWith('.') ? extension.substring(1) : extension;
    return _extIconMap[ext.toLowerCase()] ?? 'unknown';
  }

  /// 任务列表与文件列表共用的 Font Awesome 图标映射。
  static FaIconData fontAwesome(String kind, {bool expanded = false}) => switch (kind) {
    'folder' => expanded ? FontAwesomeIcons.solidFolderOpen : FontAwesomeIcons.solidFolder,
    'image' => FontAwesomeIcons.solidImage,
    'video' => FontAwesomeIcons.solidCirclePlay,
    'music' => FontAwesomeIcons.solidHeadphones,
    'text' => FontAwesomeIcons.alignLeft,
    'pdf' => FontAwesomeIcons.solidFilePdf,
    'presentation' => FontAwesomeIcons.chalkboard,
    'spreadsheet' => FontAwesomeIcons.tableCells,
    'archive' => FontAwesomeIcons.boxArchive,
    'code' => FontAwesomeIcons.code,
    'webpage' => FontAwesomeIcons.internetExplorer,
    'iso' => FontAwesomeIcons.compactDisc,
    'torrent' => FontAwesomeIcons.link,
    'app' => FontAwesomeIcons.solidWindowMaximize,
    _ => FontAwesomeIcons.solidFile,
  };

  /// 下载任务和详情页共用的双色文件图标卡片。
  static Widget tile(String path, AppColors colors, {double size = 44}) {
    final String kind = kindOf(path);
    final Color accent = colors.fileIconColor(kind);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: colors.fileTileBackground(accent), borderRadius: BorderRadius.circular(8)),
      child: FaIcon(fontAwesome(kind), size: size * 24 / 44, color: accent),
    );
  }
}
