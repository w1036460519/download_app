import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';

import '../engine/download_task_handler.dart';
import '../engine/models/task_file.dart';
import '../settings_manager.dart';
import '../utils/format_util.dart';
import 'add_torrent_task.dart';
import 'add_torrent_task_dialog.dart';
import 'add_torrent_task_popup.dart';
import 'download_colors.dart';

enum _TaskSource { link, file }

/// 链接与种子文件两种添加入口。
class AddTask extends StatefulWidget {
  const AddTask({super.key, this.avoidBottomInset = false});

  final bool avoidBottomInset;

  @override
  State<AddTask> createState() => _AddTaskState();
}

class _AddTaskState extends State<AddTask> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  _TaskSource _source = _TaskSource.link;
  bool _busy = false;
  String? _message;
  XFile? _torrentFile;
  int? _torrentSize;
  String? _torrentError;

  Set<String> _links = <String>{};

  @override
  void initState() {
    super.initState();
    _controller.addListener(_parseLinks);
  }

  void _parseLinks() {
    final String text = _controller.text;
    final Set<String> links = <String>{};
    for (final String line in text.split(RegExp(r'\r\n?|\n'))) {
      final String link = line.trim();
      if (link.isEmpty) continue;
      final Uri? uri = Uri.tryParse(link);
      if (uri != null &&
          (uri.scheme == 'magnet' || ((uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty))) {
        links.add(link);
      }
    }
    setState(() {
      _links = links;
      _message = null;
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// 删除当前行
  void _deleteCurrentLine() {
    final String text = _controller.text;
    if (text.isEmpty) return;
    final int cursor = _controller.selection.isValid
        ? _controller.selection.extentOffset.clamp(0, text.length)
        : text.length;
    final int start = cursor == 0 ? 0 : text.lastIndexOf('\n', cursor - 1) + 1;
    final int nextBreak = text.indexOf('\n', cursor);
    int from = start;
    final int end = nextBreak < 0 ? text.length : nextBreak + 1;
    // 删除末行时一并移除前面的换行符。
    if (nextBreak < 0 && from > 0) from--;
    final String updated = text.replaceRange(from, end, '');
    setState(() {
      _controller.value = TextEditingValue(
        text: updated,
        selection: TextSelection.collapsed(offset: from),
      );
      _message = null;
    });
  }

  /// 插入数据 插入换行符
  void _insertText(String value) {
    final String text = _controller.text;
    final TextSelection selection = _controller.selection;
    final int start = selection.isValid ? selection.start.clamp(0, text.length) : text.length;
    final int end = selection.isValid ? selection.end.clamp(0, text.length) : start;
    setState(() {
      _controller.value = TextEditingValue(
        text: text.replaceRange(start, end, value),
        selection: TextSelection.collapsed(offset: start + value.length),
      );
      _message = null;
    });
  }

  /// 粘贴
  Future<void> _paste() async {
    try {
      final String? text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (!mounted || _source != _TaskSource.link || text == null || text.isEmpty) return;
      _insertText(text.replaceAll('\r\n', '\n').replaceAll('\r', '\n'));
    } catch (error) {
      if (mounted && _source == _TaskSource.link) setState(() => _message = '无法读取剪贴板：$error');
    }
  }

  /// 添加链接
  Future<void> _addLinks() async {
    if (_busy) return;
    final Set<String> links = _links;
    if (links.isEmpty) return;
    if (links.length > 50) {
      setState(() => _message = '一次最多添加 50 个链接');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final List<String> failed = [];
      int added = 0;
      for (final String link in links) {
        try {
          final Set<String> result = await DownloadTaskHandler.instance.addLinkTasks([link]);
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
      // 部分成功时保留失败链接，供用户检查或重试。
      _controller.text = failed.join('\n');
      setState(() => _message = '已成功添加 $added 个任务');
    } catch (error) {
      if (mounted) setState(() => _message = '添加失败：$error');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  /// 添加文件
  Future<void> _pickFile() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
    });
    List<TaskFile>? files;
    try {
      final XFile? file = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'Torrent',
            extensions: ['torrent'],
            uniformTypeIdentifiers: ['com.bittorrent.torrent'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      setState(() {
        _torrentFile = file;
        _torrentSize = null;
        _torrentError = null;
      });
      final int size = await file.length();
      if (!mounted) return;
      final List<TaskFile>? parsed = await DownloadTaskHandler.instance.prepareTorrentFile(file.path);
      if (!mounted) return;
      setState(() {
        _torrentSize = size;
        if (parsed == null || parsed.isEmpty) _torrentError = '文件可能已损坏，请重新选择有效的种子文件。';
      });
      files = parsed;
    } catch (_) {
      if (mounted) setState(() => _torrentError = '无法读取文件，请重新选择。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    final file = _torrentFile;
    if (!mounted || file == null || files == null || files.isEmpty || ModalRoute.of(context)?.isCurrent != true) return;
    final parsedFiles = files;
    final content = AddTorrentTask(
      name: file.name,
      files: parsedFiles,
      saveLocation: switch (defaultTargetPlatform) {
        TargetPlatform.macOS ||
        TargetPlatform.windows ||
        TargetPlatform.linux => SettingsManager.instance.effectiveDownloadPath,
        _ => null,
      },
      onDownload: (selected) {
        final indexes = selected.map((file) => file.fileIndex).toSet();
        final allSelected = selected.length == parsedFiles.length;
        if (!allSelected && (indexes.length != selected.length || indexes.any((index) => index < 0))) {
          throw StateError('无法识别所选文件，请重新选择种子文件或选择全部文件。');
        }
        return DownloadTaskHandler.instance.addTorrentFiles(
          torrentFile: file.path,
          fileIndexes: allSelected ? null : (indexes.toList()..sort()),
        );
      },
    );
    final added = await switch (defaultTargetPlatform) {
      TargetPlatform.macOS ||
      TargetPlatform.windows ||
      TargetPlatform.linux => AddTorrentTaskDialog.show(context, content),
      _ => AddTorrentTaskPopup.show(context, content),
    };
    if (!mounted) return;
    if (added == true && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, true);
    }
  }

  Widget _buildTorrentPicker(BuildContext context) {
    final colors = DownloadColors(context);
    final XFile? file = _torrentFile;
    final int? size = _torrentSize;
    final String? error = _torrentError;
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Text(
            '种子文件',
            style: TextStyle(color: colors.secondary, fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (file != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.fileIconBackground,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Icon(CupertinoIcons.doc, color: colors.fileIcon),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              file.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: colors.label, fontSize: 15),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              size == null ? '种子文件' : '种子文件 · ${FormatUtil.size(size)}',
                              style: TextStyle(color: colors.secondary, fontSize: 12, fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Semantics(
                    liveRegion: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '无法解析此文件',
                          style: TextStyle(color: colors.error, fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 6),
                        Text(error, style: TextStyle(color: colors.error, fontSize: 13)),
                      ],
                    ),
                  ),
                ),
              if (file != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: ColoredBox(color: colors.separator, child: const SizedBox(height: 0.5)),
                ),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                foregroundColor: colors.action,
                onPressed: _pickFile,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        file == null ? '选择文件' : '重新选择文件',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                      ),
                    ),
                    const Icon(CupertinoIcons.chevron_right, size: 16),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Text(
            '从“文件”中选择 .torrent 文件。',
            style: TextStyle(color: colors.secondary, fontSize: 12, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final colors = DownloadColors(context);
      final Widget content = Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<_TaskSource>(
                groupValue: _source,
                backgroundColor: colors.segment,
                thumbColor: colors.selectedSegment,
                children: {
                  _TaskSource.link: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 40),
                    child: Center(
                      child: Text(
                        '链接',
                        style: TextStyle(
                          color: colors.label,
                          fontSize: 14,
                          fontWeight: _source == _TaskSource.link ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                  _TaskSource.file: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 40),
                    child: Center(
                      child: Text(
                        '文件',
                        style: TextStyle(
                          color: colors.label,
                          fontSize: 14,
                          fontWeight: _source == _TaskSource.file ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                },
                onValueChanged: (source) {
                  if (source == null || source == _source) return;
                  _focus.unfocus();
                  setState(() {
                    _source = source;
                    _message = null;
                  });
                },
              ),
            ),
            const SizedBox(height: 12),
            if (_source == _TaskSource.link) ...[
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(18)),
                  child: Column(
                    children: [
                      Expanded(
                        child: CupertinoTextField(
                          // 管理输入文本和光标选区。
                          controller: _controller,
                          // 管理输入框焦点，用于主动收起键盘。
                          focusNode: _focus,
                          // 输入为空时显示批量添加提示。
                          placeholder: '输入或粘贴下载链接，换行批量添加',
                          style: TextStyle(color: colors.label, fontSize: 17),
                          placeholderStyle: TextStyle(color: colors.secondary, fontSize: 17),
                          cursorColor: colors.action,
                          // 填满工具栏上方的剩余空间，长文本在输入框内滚动。
                          expands: true,
                          maxLines: null,
                          textAlignVertical: TextAlignVertical.top,
                          // 由外层容器绘制输入区背景。
                          decoration: null,
                          // 在文字四周预留四个逻辑像素。
                          padding: const EdgeInsets.all(4),
                          // 使用多行输入键盘。
                          keyboardType: TextInputType.multiline,
                          // 将键盘操作键设为换行。
                          textInputAction: TextInputAction.done,
                          // 关闭自动纠错，避免改写链接。
                          autocorrect: false,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildLinkOperator(),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    child: Text(
                      '已解析 ${_links.length} 个链接',
                      style: CupertinoTheme.of(context).textTheme.textStyle
                          .copyWith(fontSize: 12, color: colors.secondary, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: CupertinoButton(
                  color: colors.action,
                  sizeStyle: CupertinoButtonSize.large,
                  disabledColor: colors.action,
                  onPressed: _addLinks,
                  child: _downloadButtonContent('开始下载（${_links.length}）'),
                ),
              ),
            ] else
              Expanded(child: _buildTorrentPicker(context)),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_message!, style: TextStyle(fontSize: 13, color: colors.error)),
              ),
          ],
        ),
      );
      // 空间不足时允许滚动，加载遮罩仍覆盖整个可见区域。
      final bottomInset = widget.avoidBottomInset ? MediaQuery.paddingOf(context).bottom : 0.0;
      return PopScope(
        canPop: !_busy,
        child: Stack(
          children: [
            ExcludeSemantics(
              excluding: _busy,
              child: ExcludeFocus(
                excluding: _busy,
                child: SafeArea(
                  top: false,
                  left: widget.avoidBottomInset,
                  right: widget.avoidBottomInset,
                  bottom: widget.avoidBottomInset,
                  child: constraints.maxHeight - bottomInset < 340
                      ? SingleChildScrollView(child: SizedBox(height: 340, child: content))
                      : content,
                ),
              ),
            ),
            if (_busy) ...[
              Positioned.fill(
                child: ModalBarrier(dismissible: false, color: CupertinoColors.black.withValues(alpha: 0.28)),
              ),
              Positioned.fill(
                child: Center(
                  child: Semantics(
                    liveRegion: true,
                    label: '处理中',
                    child: const CupertinoActivityIndicator(radius: 14, color: CupertinoColors.white),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    },
  );

  Widget _downloadButtonContent(String label) => Text(
    label,
    style: const TextStyle(color: CupertinoColors.white, fontSize: 16, fontWeight: FontWeight.w600),
  );

  /// 链接操作
  Widget _buildLinkOperator() {
    final colors = DownloadColors(context);
    return Row(
      children: [
        // 换行
        CupertinoButton(
          sizeStyle: CupertinoButtonSize.small,
          borderRadius: const BorderRadius.all(Radius.circular(8)),
          color: colors.segment,
          disabledColor: colors.segment,
          foregroundColor: colors.secondary,
          onPressed: () => _insertText('\n'),
          child: Text("换行", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
        ),
        // 删除行
        SizedBox(width: 8),
        CupertinoButton(
          sizeStyle: CupertinoButtonSize.small,
          borderRadius: const BorderRadius.all(Radius.circular(8)),
          color: colors.segment,
          disabledColor: colors.segment,
          foregroundColor: _controller.text.isNotEmpty ? colors.secondary : colors.disabled,
          onPressed: _controller.text.isNotEmpty ? _deleteCurrentLine : null,
          child: Text("删除行", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
        ),
        // 清空
        SizedBox(width: 8),
        CupertinoButton(
          sizeStyle: CupertinoButtonSize.small,
          borderRadius: const BorderRadius.all(Radius.circular(8)),
          color: colors.segment,
          disabledColor: colors.segment,
          foregroundColor: _controller.text.isNotEmpty ? colors.secondary : colors.disabled,
          onPressed: _controller.text.isNotEmpty
              ? () => setState(() {
                  _controller.clear();
                  _message = null;
                })
              : null,
          child: Text("清空", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
        ),

        // 粘贴
        SizedBox(width: 8),
        CupertinoButton(
          sizeStyle: CupertinoButtonSize.small,
          borderRadius: const BorderRadius.all(Radius.circular(8)),
          color: colors.segment,
          disabledColor: colors.segment,
          foregroundColor: colors.secondary,
          onPressed: _paste,
          child: Text("粘贴", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
        ),
        Spacer(),
        if (MediaQuery.viewInsetsOf(context).bottom > 0)
          CupertinoButton(
            sizeStyle: CupertinoButtonSize.small,
            borderRadius: const BorderRadius.all(Radius.circular(8)),
            color: colors.segment,
            foregroundColor: colors.secondary,
            onPressed: _focus.unfocus,
            child: const Icon(CupertinoIcons.keyboard_chevron_compact_down, semanticLabel: '收起键盘'),
          ),
      ],
    );
  }
}
