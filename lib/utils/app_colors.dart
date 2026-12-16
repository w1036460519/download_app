import 'package:cupertino_ui/cupertino_ui.dart';

import '../task_status.dart';

/// App 共用的浅色和深色配色，按用途定义背景、文字和交互状态。
class AppColors {
  /// Cupertino 主题主色，随浅色、深色和增强对比度切换。
  static const primary = CupertinoColors.systemBlue;

  // 小字号操作文字使用对比度更清楚的蓝色色阶。
  static const _blue300 = Color(0xFF64B5F6);
  static const _blue900 = Color(0xFF0D47A1);

  AppColors(BuildContext context)
    : _context = context,
      _dark = CupertinoTheme.brightnessOf(context) == Brightness.dark,
      action = CupertinoDynamicColor.resolve(CupertinoTheme.of(context).primaryColor, context),
      destructive = CupertinoColors.systemRed.resolveFrom(context);

  final BuildContext _context;
  final bool _dark;

  Color _color(int light, int dark) => Color(_dark ? dark : light);

  /// 移动端的非分组页面底色。
  Color get page => CupertinoColors.systemBackground.resolveFrom(_context);

  /// 页面底色。
  Color get panel => _dark ? const Color(0xFF1C1C1E) : CupertinoColors.systemGroupedBackground.resolveFrom(_context);

  /// 列表、卡片和详情区块。
  Color get surface =>
      _dark ? const Color(0xFF2C2C2E) : CupertinoColors.secondarySystemBackground.resolveFrom(_context);

  /// 需要实底的自绘面板。系统对话框和 Glass 继续使用各自的材质。
  Color get elevatedSurface => _color(0xFFFFFFFF, 0xFF3A3A3C);

  /// 主文字色，用于标题、正文和文件名。
  Color get label => _color(0xFF1C1C1E, 0xFFF5F5F7);

  TextStyle get itemNameStyle => TextStyle(color: label, fontSize: 15, fontWeight: FontWeight.w500);

  TextStyle get itemMetadataStyle => TextStyle(
    color: secondary,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// 次级文字色，用于大小、时间、数量等属性信息。
  Color get secondary => _color(0xFF6D6D72, 0xFFAEAEB2);

  /// 随系统外观变化的操作蓝，用于图标和进度指示。
  final Color action;

  /// 主按钮前景。玻璃背景由 GlassButtonStyle.prominent 提供。
  Color get onFilledAction => CupertinoColors.white;

  /// 小字号操作文字的蓝色，适合页面底色和浅色按钮底。
  Color get actionLabel => _dark ? _blue300 : _blue900;

  /// 选中整行时使用的浅染色背景。
  Color get selectedControl => Color.alphaBlend(action.withValues(alpha: 0.14), panel);

  /// 多选列表的整行背景，保留文字和图标的原色。
  Color get selectedRowFill => CupertinoColors.systemFill.resolveFrom(_context);

  /// 禁用操作的文字和图标。
  Color get disabled => _color(0xFFB0B0B6, 0xFF636366);

  /// 中性弱化背景，文字与 onMutedSurface 搭配。
  Color get mutedSurface => _color(0xFFE3E3E8, 0xFF38383A);
  Color get onMutedSurface => _color(0xFF626268, 0xFFAEAEB2);

  /// 交互按下时覆盖内容的中性灰，随系统外观切换。
  Color get pressedOverlay => CupertinoColors.systemGrey.resolveFrom(_context).withValues(alpha: 0.32);

  /// 凹陷区域的底色，选中块使用主题主色。
  Color get recessedSurface => _color(0xFFE3E3E8, 0xFF252527);
  Color get separator => _color(0xFFDCDCE0, 0xFF48484A);

  /// 删除、清空及确认操作的图标和文字共用系统红，错误提示使用 error。
  final Color destructive;

  /// 可交互控件的轮廓，例如未选中的勾选框。
  Color get controlOutline => _color(0xFF828288, 0xFF88888D);

  /// 空间不足等仍可调整的预警，提交失败使用 error。
  Color get warning => _color(0xFF974800, 0xFFFFB65C);

  Color taskStatusColor(TaskStatus status, {bool text = false}) => switch (status) {
    TaskStatus.downloading || TaskStatus.resolving => text ? actionLabel : action,
    TaskStatus.completed => success,
    TaskStatus.error || TaskStatus.fail || TaskStatus.invalidated => error,
    _ => text ? secondary : disabled,
  };

  Color progressColor(TaskStatus status) => switch (status) {
    TaskStatus.downloading => action,
    TaskStatus.completed => success,
    _ => disabled,
  };

  /// 传输速率曲线与各自图例共用的颜色。
  Color get downloadData => action;
  Color get uploadData => _color(0xFF23813E, 0xFF30D158);

  /// 媒体播放和视频覆盖层使用固定配色，以适应画面亮度变化。
  static const Color mediaBackground = CupertinoColors.black;
  static const Color mediaForeground = CupertinoColors.white;
  static const Color mediaControlSurface = Color(0xB3292929);
  static const Color mediaControlForeground = Color(0xFFC8C8C8);

  Color get error => _color(0xFFB42318, 0xFFFF8D85);

  TextStyle editorCaption({bool error = false}) =>
      TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: error ? this.error : secondary);

  /// 普通文件沿用「其他」类别的灰色。
  Color get fileIcon => otherAccent;

  /// 文件和任务视图共用的图标色，随系统外观切换。
  Color fileIconColor(String kind) => switch (kind) {
    'folder' => CupertinoColors.systemCyan.resolveFrom(_context),
    'image' => imageAccent,
    'video' => videoAccent,
    'unknown' => unknownAccent,
    _ => fileIcon,
  };

  Color get fileIconBackground => fileTileBackground(fileIcon);
  Color get success => _color(0xFF137A39, 0xFF68D98D);

  // 与 assets/icons/file_types 的 SVG 主色一致，分类色只用于图形。
  Color get imageAccent => const Color(0xFFFFC757);
  Color get videoAccent => const Color(0xFF1296DB);
  Color get unknownAccent => const Color(0xFFCCCCCC);

  Color get otherAccent => _color(0xFF76767D, 0xFFAEAEB2);

  Color fileTileBackground(Color accent) => Color.alphaBlend(accent.withValues(alpha: _dark ? 0.19 : 0.10), surface);
}
