import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../log_manager.dart';

/// 短提示只显示操作结果，诊断信息留在日志中。
void desktopError(BuildContext context, String message, [Object? detail]) {
  if (detail != null) LogManager.instance.e('[桌面] $message $detail');
  if (context.mounted) GlassToast.show(context, message: message, type: GlassToastType.error);
}
