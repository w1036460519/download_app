import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../engine/download_task_handler.dart';
import '../../settings_manager.dart';
import '../../utils/app_colors.dart';

class DesktopLinkDialog extends StatefulWidget {
  const DesktopLinkDialog({super.key});

  static Future<void> show(BuildContext context) =>
      showCupertinoDialog<void>(context: context, builder: (_) => const DesktopLinkDialog());

  @override
  State<DesktopLinkDialog> createState() => _DesktopLinkDialogState();
}

class _DesktopLinkDialogState extends State<DesktopLinkDialog> {
  final input = TextEditingController();
  final links = <String>{};
  bool busy = false;
  bool invalid = false;
  String? error;
  String? folder;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void parse(String value) {
    links.clear();
    invalid = false;
    error = null;
    for (final line in value.split(RegExp(r'\r\n?|\n'))) {
      final text = line.trim();
      if (text.isEmpty) continue;
      final uri = Uri.tryParse(text);
      if (uri == null ||
          !((uri.isScheme('https') || uri.isScheme('http')) && uri.host.isNotEmpty ||
              uri.isScheme('magnet') && RegExp(r'(^|&)xt=.+', caseSensitive: false).hasMatch(uri.query))) {
        invalid = true;
        error = '请检查链接格式，每行填写一个链接';
        continue;
      }
      links.add(text);
    }
    if (links.length > 50) error = '一次最多添加 50 个链接';
  }

  Future<void> changeFolder() async {
    setState(() => busy = true);
    try {
      folder = await SettingsManager.instance.pickTaskFolder() ?? folder;
    } catch (e) {
      if (!mounted) return;
      await showCupertinoDialog<void>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: const Text('无法选择目录'),
          content: Text('$e'),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('好'))],
        ),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    if (busy || links.isEmpty) return;
    setState(() => busy = true);
    final directory = folder ?? SettingsManager.instance.effectiveDownloadPath;
    final failed = <String>[];
    for (final link in links.toList()) {
      if (!mounted) return;
      try {
        final result = await DownloadTaskHandler.instance.addLinkTasks([link], savePath: directory);
        if (result.isEmpty) failed.add(link);
      } catch (_) {
        failed.add(link);
      }
    }
    if (!mounted) return;
    if (failed.isEmpty) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      busy = false;
      input.text = failed.join('\n');
      parse(input.text);
      error = '有 ${failed.length} 个链接添加失败，已保留供重试';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final canSubmit = !busy && !invalid && links.isNotEmpty && links.length <= 50;
    const shape = LiquidRoundedRectangle(borderRadius: 8);
    return PopScope(
      canPop: !busy,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Container(
            width: 480,
            decoration: BoxDecoration(
              color: c.panel,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.separator, width: .5),
              boxShadow: const [BoxShadow(color: Color(0x30000000), blurRadius: 26, offset: Offset(0, 8))],
            ),
            padding: const EdgeInsets.all(16),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 10,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      Icon(CupertinoIcons.link, color: c.action, size: 21),
                      Expanded(
                        child: Text(
                          '添加链接',
                          style: TextStyle(color: c.label, fontSize: 17, fontWeight: FontWeight.w600),
                        ),
                      ),
                      GlassIconButton(
                        icon: const Icon(CupertinoIcons.xmark),
                        size: 28,
                        iconSize: 14,
                        semanticLabel: '关闭',
                        onPressed: busy ? null : () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text('支持 HTTP、HTTPS 和磁力链接，每行一个', style: c.itemMetadataStyle),
                  ),
                  GlassTextArea(
                    controller: input,
                    autofocus: true,
                    enabled: !busy,
                    autocorrect: false,
                    enableSuggestions: false,
                    minLines: 4,
                    maxLines: 5,
                    placeholder: '粘贴下载链接',
                    padding: const EdgeInsets.all(10),
                    textStyle: TextStyle(fontSize: 14, color: c.label),
                    shape: const LiquidRoundedRectangle(borderRadius: 8),
                    onChanged: (text) {
                      final previous = (links.length, invalid, error);
                      parse(text);
                      if ((links.length, invalid, error) != previous) setState(() {});
                    },
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          error ?? '已识别 ${links.length} 个链接',
                          style: c.itemMetadataStyle.copyWith(color: error == null ? c.secondary : c.error),
                        ),
                      ),
                      Text('${links.length} / 50', style: c.itemMetadataStyle),
                    ],
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 32),
                    onPressed: busy ? null : changeFolder,
                    child: Row(
                      spacing: 10,
                      children: [
                        Text('保存位置', style: c.itemMetadataStyle),
                        Expanded(
                          child: Text(
                            folder ?? SettingsManager.instance.effectiveDownloadPath,
                            style: c.itemMetadataStyle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Icon(CupertinoIcons.chevron_right, size: 12, color: c.secondary),
                      ],
                    ),
                  ),
                  GlassDivider(height: .5, color: c.separator),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    spacing: 10,
                    children: [
                      GlassButton.custom(
                        shape: shape,
                        width: 72,
                        height: 32,
                        style: GlassButtonStyle.clear,
                        enabled: !busy,
                        onTap: () => Navigator.pop(context),
                        child: Text('取消', style: TextStyle(color: c.label, fontSize: 13)),
                      ),
                      GlassButton.custom(
                        shape: shape,
                        width: 126,
                        height: 32,
                        style: GlassButtonStyle.prominent,
                        enabled: canSubmit,
                        onTap: submit,
                        child: busy
                            ? const CupertinoActivityIndicator()
                            : Text(
                                links.isEmpty ? '添加任务' : '添加 ${links.length} 个任务',
                                style: TextStyle(fontSize: 13, color: canSubmit ? CupertinoColors.white : c.label),
                              ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
