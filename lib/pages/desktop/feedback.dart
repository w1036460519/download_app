import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../log_manager.dart';

/// 提示和批量错误明细可能含文件名或链接，日志只保留已知操作和异常类型。
void desktopError(BuildContext context, String message, [Object? detail]) {
  if (detail != null) {
    final action = switch (message) {
      '无法选择目录' || '无法选择下载位置' || '无法打开目录' || '无法打开种子文件' || '无法解析种子文件' || '复制失败' => message,
      _ => detail is String ? '批量操作失败' : '操作失败',
    };
    LogManager.instance.e('[桌面] $action type=${detail.runtimeType}');
  }
  if (context.mounted) GlassToast.show(context, message: message, type: GlassToastType.error);
}
