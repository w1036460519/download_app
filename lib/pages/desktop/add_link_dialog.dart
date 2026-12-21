import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../download_space.dart';
import '../../engine/download_task_handler.dart';
import '../../engine/engine_config.dart';
import '../../settings_manager.dart';
import '../../utils/app_colors.dart';
import 'feedback.dart';

class DesktopLinkDialog extends StatefulWidget {
  const DesktopLinkDialog({super.key, this.handler});
  final DownloadTaskHandler? handler;

  static Future<void> show(BuildContext context) => showCupertinoDialog<void>(
    context: context,
    builder: (context) => CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false): () => Navigator.of(context).maybePop(),
      },
      child: const DesktopLinkDialog(),
    ),
  );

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
  final sourceHint = ValueNotifier<String?>(null);

  @override
  void dispose() {
    sourceHint.dispose();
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
      if (text.toLowerCase().startsWith('ed2k://|file|')) {
        links.add(text);
        continue;
      }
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
    sourceHint.value = EngineConfig.instance.sourceHint(links);
  }

  Future<void> changeFolder() async {
    setState(() => busy = true);
    try {
      folder = await SettingsManager.instance.pickTaskFolder() ?? folder;
    } catch (e) {
      if (!mounted) return;
      desktopError(context, '无法选择目录', e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    if (busy || links.isEmpty) return;
    setState(() => busy = true);
    final directory = folder ?? SettingsManager.instance.effectiveDownloadPath;
    final failed = <String>[];
    final handler = widget.handler ?? DownloadTaskHandler.instance;
    var added = false;
    for (final link in links.toList()) {
      if (!mounted) break;
      try {
        final result = await handler.addLinkTasks([link], savePath: directory);
        if (result.isEmpty) {
          failed.add(link);
        } else {
          added = true;
        }
      } catch (_) {
        failed.add(link);
      }
    }
    // 一批链接共用同一保存目录，部分成功也只查一次。
    if (added) unawaited(DownloadSpace.refresh(directory));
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
    final linkStyle = TextStyle(fontSize: 13, height: 1.35, color: c.label);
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
                    child: ValueListenableBuilder<String?>(
                      valueListenable: sourceHint,
                      builder: (_, hint, _) =>
                          Text(hint ?? '支持 HTTP、HTTPS、ED2K 和磁力链接，每行一个', style: c.itemMetadataStyle),
                    ),
                  ),
                  GlassTextArea(
                    controller: input,
                    autofocus: true,
                    enabled: !busy,
                    autocorrect: false,
                    enableSuggestions: false,
                    minLines: 8,
                    maxLines: 9,
                    placeholder: '粘贴下载链接',
                    padding: const EdgeInsets.all(10),
                    textStyle: linkStyle,
                    placeholderStyle: linkStyle.copyWith(color: c.secondary),
                    shape: const LiquidRoundedRectangle(borderRadius: 8),
                    onChanged: (text) {
                      final previous = (links.length, invalid, error);
                      parse(text);
                      if ((links.length, invalid, error) != previous) setState(() {});
                    },
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 32),
                    onPressed: kIsWeb || busy ? null : changeFolder,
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
                        if (!kIsWeb) Icon(CupertinoIcons.chevron_right, size: 12, color: c.secondary),
                      ],
                    ),
                  ),
                  GlassDivider(height: .5, color: c.separator),
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Text(
                          error ?? '已识别 ${links.length} 个链接',
                          style: c.itemMetadataStyle.copyWith(color: error == null ? c.secondary : c.error),
                        ),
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
                                style: TextStyle(fontSize: 13, color: canSubmit ? c.onFilledAction : c.label),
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
