import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_selector/file_selector.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../download_space.dart';
import '../engine/download_task_handler.dart';
import '../engine/engine_config.dart';
import '../engine/models/task_file.dart';
import '../settings_manager.dart';
import '../utils/app_colors.dart';
import '../utils/format_util.dart';
import 'add_torrent_task.dart';
import 'multiline_input.dart';

enum _TaskSource { link, file }

/// 链接与种子文件两种添加入口。
class AddTask extends StatefulWidget {
  const AddTask({super.key, this.avoidBottomInset = false, this.pickTorrent, this.handler});

  final bool avoidBottomInset;
  final Future<XFile?> Function()? pickTorrent;
  final DownloadTaskHandler? handler;

  @override
  State<AddTask> createState() => _AddTaskState();
}

class _AddTaskState extends State<AddTask> {
  final TextEditingController _controller = TextEditingController();
  _TaskSource _source = _TaskSource.link;
  bool _busy = false;
  String? _message;
  String? _sourceHint;
  XFile? _torrentFile;
  int? _torrentSize;
  String? _torrentError;

  Set<String> _links = <String>{};

  void _parseLinks(String text) {
    final Set<String> links = <String>{};
    for (final String line in text.split(RegExp(r'\r\n?|\n'))) {
      final String link = line.trim();
      if (link.isEmpty) continue;
      if (link.toLowerCase().startsWith('ed2k://|file|')) {
        links.add(link);
        continue;
      }
      final Uri? uri = Uri.tryParse(link);
      if (uri != null &&
          (uri.scheme == 'magnet' || ((uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty))) {
        links.add(link);
      }
    }
    final hint = EngineConfig.instance.sourceHint(links);
    final changed = links.length != _links.length || _message != null || _sourceHint != hint;
    _links = links;
    _sourceHint = hint;
    if (changed) setState(() => _message = null);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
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
      final directory = SettingsManager.instance.effectiveDownloadPath;
      final handler = widget.handler ?? DownloadTaskHandler.instance;
      int added = 0;
      for (final String link in links) {
        try {
          final Set<String> result = await handler.addLinkTasks([link], savePath: directory);
          if (result.isEmpty) {
            failed.add(link);
          } else {
            added++;
          }
        } catch (_) {
          failed.add(link);
        }
      }
      if (added > 0) unawaited(DownloadSpace.refresh(directory));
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
    final route = ModalRoute.of(context);
    // 弹窗退出动画期间仍可能 mounted，已关闭的窗口不再消费解析结果。
    bool active() => mounted && route?.isActive == true;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
    });
    ({String infoHash, String name, List<TaskFile> files})? parsed;
    try {
      final XFile? file =
          await (widget.pickTorrent?.call() ??
              openFile(
                acceptedTypeGroups: [
                  const XTypeGroup(
                    label: 'Torrent',
                    extensions: ['torrent'],
                    uniformTypeIdentifiers: ['com.bittorrent.torrent'],
                  ),
                ],
              ));
      if (file == null || !active()) return;
      setState(() {
        _torrentFile = file;
        _torrentSize = null;
        _torrentError = null;
      });
      final size = await file.length();
      if (!active()) return;
      parsed = await (widget.handler ?? DownloadTaskHandler.instance).prepareTorrentFile(file.path);
      if (!active()) return;
      setState(() {
        _torrentSize = size;
        if (parsed?.files.isNotEmpty != true) _torrentError = '文件可能已损坏，请重新选择有效的种子文件。';
      });
    } catch (_) {
      if (active()) setState(() => _torrentError = '无法读取文件，请重新选择。');
    } finally {
      if (active()) setState(() => _busy = false);
    }
    final file = _torrentFile;
    final torrent = parsed;
    if (!mounted ||
        file == null ||
        torrent == null ||
        torrent.files.isEmpty ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final parsedFiles = torrent.files;
    final settings = SettingsManager.instance;
    final isDesktop = settings.isDesktop;
    final content = AddTorrentTask(
      name: file.name,
      files: parsedFiles,
      saveLocation: isDesktop ? settings.effectiveDownloadPath : null,
      onDownload: (selected) async {
        final directory = settings.effectiveDownloadPath;
        final ok = await (widget.handler ?? DownloadTaskHandler.instance).addTorrentFiles(
          savePath: directory,
          torrentFile: file.path,
          infoHash: torrent.infoHash,
          fileIndexes: selected.map((f) => f.fileIndex).toList(),
        );
        if (ok) unawaited(DownloadSpace.refresh(directory));
        return ok;
      },
    );
    final bool? added = await Navigator.of(context)
        .push<bool>(CupertinoPageRoute<bool>(fullscreenDialog: true, builder: (_) => content));
    if (!mounted) return;
    if (added == true && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, true);
    }
  }

  Widget _buildTorrentPicker(BuildContext context) {
    final colors = AppColors(context);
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
                foregroundColor: colors.label,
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
      final colors = AppColors(context);
      final Widget content = Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            GlassSegmentedControl(
              height: 44,
              borderRadius: 8,
              selectedTextStyle: const TextStyle(fontSize: 17),
              unselectedTextStyle: const TextStyle(fontSize: 17),
              segments: const [
                GlassSegment(label: '链接'),
                GlassSegment(label: '文件'),
              ],
              selectedIndex: _source.index,
              onSegmentSelected: (index) {
                final _TaskSource source = _TaskSource.values[index];
                if (_busy || source == _source) return;
                FocusScope.of(context).unfocus();
                setState(() {
                  _source = source;
                  _message = null;
                });
              },
            ),
            const SizedBox(height: 12),
            if (_source == _TaskSource.link) ...[
              Expanded(
                child: MultilineInput(
                  controller: _controller,
                  placeholder: '输入或粘贴下载链接，换行批量添加',
                  enabled: !_busy,
                  onChanged: _parseLinks,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(_sourceHint ?? '已解析 ${_links.length} 个链接', style: colors.editorCaption()),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: GlassButton.custom(
                  height: 44,
                  shape: const LiquidRoundedRectangle(borderRadius: 22),
                  style: GlassButtonStyle.prominent,
                  enabled: !_busy,
                  onTap: _addLinks,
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
        canPop: !_busy || _source == _TaskSource.file,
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

  Widget _downloadButtonContent(String label) =>
      Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600));
}
