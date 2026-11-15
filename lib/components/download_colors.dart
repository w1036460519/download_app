import 'package:cupertino_ui/cupertino_ui.dart';

/// 下载列表与添加任务流程共用的浅色和深色配色。
class DownloadColors {
  DownloadColors(BuildContext context) : _dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;

  final bool _dark;

  Color _color(int light, int dark) => Color(_dark ? dark : light);

  Color get panel => _color(0xFFF2F2F7, 0xFF1C1C1E);

  Color get surface => _color(0xFFFFFFFF, 0xFF2C2C2E);

  Color get label => _color(0xFF1C1C1E, 0xFFF5F5F7);

  Color get secondary => _color(0xFF6D6D72, 0xFFAEAEB2);

  Color get action => _color(0xFF007AFF, 0xFF0A84FF);

  Color get selectedControl => Color.alphaBlend(action.withValues(alpha: 0.14), panel);

  Color get disabled => _color(0xFFB0B0B6, 0xFF636366);

  Color get segment => _color(0xFFE3E3E8, 0xFF38383A);

  Color get selectedSegment => _color(0xFFFFFFFF, 0xFF636366);

  Color get separator => _color(0xFFDCDCE0, 0xFF48484A);

  Color get error => _color(0xFFB42318, 0xFFFF8D85);

  Color get fileIcon => _color(0xFF007AFF, 0xFF64AAFF);

  Color get fileIconBackground => _color(0xFFEDF4FF, 0xFF20334B);
}
