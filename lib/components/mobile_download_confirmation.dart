import 'package:cupertino_ui/cupertino_ui.dart';

import '../network_manager.dart';
import '../settings_manager.dart';

/// 在蜂窝网络下继续任务前，确认是否打开全局移动网络设置。
Future<bool> confirmMobileDownload(BuildContext context) async {
  final settings = SettingsManager.instance;
  if (settings.mobileNetworkEnabled == true || NetworkManager.instance.currentType != NetworkType.mobile) {
    return true;
  }

  final allow = await showCupertinoDialog<bool>(
    context: context,
    builder: (dialogContext) => CupertinoAlertDialog(
      title: const Text('允许使用移动网络？'),
      content: const Text('当前正在使用移动网络。允许后将开启「允许使用移动网络」并继续下载，可能消耗移动数据。'),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('不允许')),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('允许'),
        ),
      ],
    ),
  );

  if (allow != true || !context.mounted) return false;
  if (await settings.saveMobileNetwork(true)) return true;
  if (!context.mounted) return false;
  await showCupertinoDialog<void>(
    context: context,
    builder: (dialogContext) => CupertinoAlertDialog(
      title: const Text('未开启移动网络'),
      content: const Text('网络偏好保存失败，请稍后重试。'),
      actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialogContext), child: const Text('好'))],
    ),
  );
  return false;
}
