import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

import '../engine/download_task_handler.dart';

/// 链接与种子文件两种添加入口。
class AddTaskPopup extends StatefulWidget {
  const AddTaskPopup({super.key});
  @override
  State<AddTaskPopup> createState() => _AddTaskPopupState();
}

class _AddTaskPopupState extends State<AddTaskPopup> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _deleteCurrentLine() {
    final text = _controller.text;
    if (text.isEmpty) return;
    final cursor = _controller.selection.isValid
        ? _controller.selection.extentOffset.clamp(0, text.length)
        : text.length;
    final start = cursor == 0 ? 0 : text.lastIndexOf('\n', cursor - 1) + 1;
    final nextBreak = text.indexOf('\n', cursor);
    var from = start;
    final end = nextBreak < 0 ? text.length : nextBreak + 1;
    if (nextBreak < 0 && from > 0) from--;
    final updated = text.replaceRange(from, end, '');
    setState(() {
      _controller.value = TextEditingValue(
        text: updated,
        selection: TextSelection.collapsed(offset: from),
      );
      _message = null;
    });
  }

  Widget _inputAction(String title, VoidCallback action) => CupertinoButton(
    minimumSize: const Size(0, 30),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    borderRadius: BorderRadius.circular(8),
    color: CupertinoColors.tertiarySystemFill.resolveFrom(context),
    foregroundColor: CupertinoColors.label.resolveFrom(context),
    onPressed: _busy ? null : action,
    child: Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
  );

  Future<void> _paste() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted || data?.text == null) return;
      final selection = _controller.selection;
      final start = selection.isValid ? selection.start : _controller.text.length;
      final end = selection.isValid ? selection.end : start;
      final text = _controller.text.replaceRange(start, end, data!.text!);
      setState(
        () => _controller.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: start + data.text!.length),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _message = '无法读取剪贴板：$error');
    }
  }

  Future<void> _addLinks() async {
    final links = _controller.text
        .split(RegExp(r'\r?\n'))
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toSet()
        .toList();
    if (links.isEmpty) return;
    if (links.length > 50) {
      setState(() => _message = '一次最多添加 50 个链接');
      return;
    }
    final invalid = links.where((v) {
      final uri = Uri.tryParse(v);
      return uri == null ||
          !(uri.scheme == 'magnet' || ((uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty));
    });
    if (invalid.isNotEmpty) {
      setState(() => _message = '请输入 HTTP、HTTPS 或磁力链接，每行一个');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final failed = <String>[];
      var added = 0;
      for (final link in links) {
        try {
          final result = await DownloadTaskHandler.instance.addLinkTasks([link]);
          if (result.isEmpty) {
            failed.add(link);
          } else {
            added++;
          }
        } catch (_) {
          failed.add(link);
        }
      }
      if (!mounted) return;
      if (failed.isEmpty) {
        Navigator.pop(context, true);
        return;
      }
      _controller.text = failed.join('\n');
      setState(() => _message = '已添加 $added 个，其余添加失败，请检查链接或日志');
    } catch (error) {
      if (mounted) setState(() => _message = '添加失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickFile() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'Torrent',
            extensions: ['torrent'],
            uniformTypeIdentifiers: ['org.bittorrent.torrent'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      final handler = DownloadTaskHandler.instance;
      final parsed = await handler.prepareTorrentFile(file.path);
      if (parsed == null) throw StateError('无法解析所选文件');
      // 当前入口按种子全选添加；后续可在此接文件选择页面。
      final hash = await handler.addTorrentFiles(infoHash: parsed.infoHash, torrentFile: file.path);
      if (hash == null) throw StateError('文件任务添加失败');
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _message = '添加失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: CupertinoPopupSurface(
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const SizedBox(width: 44),
                    const Expanded(
                      child: Center(
                        child: Text('添加任务', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                      ),
                    ),
                    CupertinoButton(
                      minimumSize: const Size(44, 44),
                      padding: EdgeInsets.zero,
                      foregroundColor: CupertinoColors.secondaryLabel.resolveFrom(context),
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      child: const Icon(CupertinoIcons.xmark_circle_fill, size: 28, semanticLabel: '关闭'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: CupertinoColors.secondarySystemGroupedBackground.resolveFrom(context),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    children: [
                      CupertinoTextField(
                        controller: _controller,
                        enabled: !_busy,
                        placeholder: '输入链接，换行批量添加',
                        minLines: 4,
                        maxLines: 6,
                        decoration: null,
                        padding: const EdgeInsets.all(4),
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        autocorrect: false,
                        enableSuggestions: false,
                        onChanged: (_) => setState(() => _message = null),
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.end,
                          children: [
                            if (_controller.text.isNotEmpty) ...[
                              _inputAction('删除当前行', _deleteCurrentLine),
                              _inputAction(
                                '清空',
                                () => setState(() {
                                  _controller.clear();
                                  _message = null;
                                }),
                              ),
                            ],
                            _inputAction('粘贴', _paste),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton.filled(
                    minimumSize: const Size(44, 50),
                    borderRadius: BorderRadius.circular(12),
                    onPressed: _busy ? null : _addLinks,
                    child: _busy
                        ? const CupertinoActivityIndicator()
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(CupertinoIcons.link, size: 22),
                              SizedBox(width: 10),
                              Text('通过链接', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton.filled(
                    minimumSize: const Size(44, 50),
                    borderRadius: BorderRadius.circular(12),
                    onPressed: _busy ? null : _pickFile,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(CupertinoIcons.folder, size: 22),
                        SizedBox(width: 10),
                        Text('通过文件', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ),
                if (_message != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _message!,
                      style: TextStyle(fontSize: 13, color: CupertinoColors.systemRed.resolveFrom(context)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
