import 'package:cupertino_ui/cupertino_ui.dart';

import '../engine/models/task_file.dart';
import '../utils/format_util.dart';
import 'download_colors.dart';
import 'torrent_file_details.dart';

class AddTorrentTask extends StatefulWidget {
  const AddTorrentTask({
    super.key,
    required this.name,
    required this.files,
    this.saveLocation,
    this.availableBytes,
    this.onChooseLocation,
    this.onDownload,
  });

  final String name;
  final List<TaskFile> files;
  final String? saveLocation;
  final int? availableBytes;
  final VoidCallback? onChooseLocation;
  final Future<bool> Function(Set<TaskFile>)? onDownload;

  @override
  State<AddTorrentTask> createState() => _AddTorrentTaskState();
}

class _AddTorrentTaskState extends State<AddTorrentTask> {
  late Set<TaskFile> _selected = widget.files.toSet();

  bool _submitting = false;
  String? _error;

  Future<void> _submit() async {
    final Future<bool> Function(Set<TaskFile>)? download = widget.onDownload;
    if (_submitting || download == null || _selected.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final bool added = await download(Set.unmodifiable(_selected));
      if (!mounted) return;
      if (added) {
        Navigator.pop(context, true);
      } else {
        setState(() => _error = '添加种子任务失败，请重试。');
      }
    } on StateError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = '添加种子任务失败，请重试。');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final DownloadColors colors = DownloadColors(context);
    final List<TorrentFileNode> roots = TorrentFileNode.buildTree(widget.files);
    final TorrentFileNode? root = roots.length == 1 ? roots.single : null;
    final int selectedSize = _selected.fold(0, (sum, file) => sum + file.totalSize);
    final int? available = widget.availableBytes;
    return PopScope(
      canPop: !_submitting,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (root != null)
              DecoratedBox(
                decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 44,
                        decoration: BoxDecoration(
                          color: colors.fileIconBackground,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(CupertinoIcons.doc, color: colors.fileIcon, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              root.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: colors.label, fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${widget.files.length} 个文件 · 共 ${FormatUtil.size(root.size)}',
                              style: TextStyle(color: colors.secondary, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Expanded(
              child: TorrentFileDetails(
                files: widget.files,
                roots: roots,
                selected: _selected,
                onSelectionChanged: _submitting ? null : (selection) => setState(() => _selected = selection),
              ),
            ),
            const SizedBox(height: 8),
            ColoredBox(color: colors.separator, child: const SizedBox(height: 0.5)),
            if (widget.saveLocation case final saveLocation?)
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: _submitting ? null : widget.onChooseLocation,
                child: Row(
                  children: [
                    Text('保存位置', style: TextStyle(color: colors.secondary, fontSize: 13)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        saveLocation,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: TextStyle(color: colors.label, fontSize: 15),
                      ),
                    ),
                    if (widget.onChooseLocation != null) ...[
                      const SizedBox(width: 6),
                      Icon(CupertinoIcons.chevron_right, color: colors.secondary, size: 14),
                    ],
                  ],
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '已选 ${_selected.length} 项',
                        style: TextStyle(color: colors.label, fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${FormatUtil.size(selectedSize)}${available == null ? '' : ' · 剩余空间 ${FormatUtil.size(available)}'}',
                        style: TextStyle(color: colors.secondary, fontSize: 12, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                CupertinoButton(
                  color: colors.action,
                  disabledColor: colors.disabled,
                  onPressed: _selected.isEmpty || widget.onDownload == null || _submitting ? null : _submit,
                  child: _submitting
                      ? const CupertinoActivityIndicator(color: CupertinoColors.white)
                      : const Text(
                          '开始下载',
                          style: TextStyle(color: CupertinoColors.white, fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                ),
              ],
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(error, style: TextStyle(color: colors.error, fontSize: 13)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
