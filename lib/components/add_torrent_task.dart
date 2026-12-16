import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../engine/models/task_file.dart';
import '../utils/format_util.dart';
import '../utils/app_colors.dart';
import '../torrent_file_page.dart';
import 'add_task_header.dart';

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
    final AppColors colors = AppColors(context);
    final int totalSize = widget.files.fold(0, (sum, file) => sum + file.totalSize);
    final int selectedSize = _selected.fold(0, (sum, file) => sum + file.totalSize);
    final int? available = widget.availableBytes;
    final insufficientSpace = available != null && selectedSize > available;
    final bool allSelected = _selected.length == widget.files.length;
    final bool canDownload = _selected.isNotEmpty && widget.onDownload != null && !_submitting;
    return PopScope(
      canPop: !_submitting,
      child: GlassScaffold(
        backgroundColor: colors.page,
        body: SafeArea(
          child: Column(
            children: [
              const AddTaskHeader(),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: GlassContainer(
                          shape: const LiquidRoundedRectangle(borderRadius: 12),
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
                                      widget.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: colors.label, fontSize: 15, fontWeight: FontWeight.w600),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${widget.files.length} 个文件 · 共 ${FormatUtil.size(totalSize)}',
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
                        child: TorrentFilePage(
                          files: widget.files,
                          selected: _selected,
                          showSelectionCount: true,
                          onSelectionChanged: _submitting ? null : (selection) => setState(() => _selected = selection),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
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
                            if (_error case final error?)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(error, style: TextStyle(color: colors.error, fontSize: 13)),
                                ),
                              ),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '已选 ${_selected.length}/${widget.files.length} 项 · ${FormatUtil.size(selectedSize)}'
                                    '${available == null ? '' : ' · 剩余空间 ${FormatUtil.size(available)}'}'
                                    '${insufficientSpace ? '（空间不足）' : ''}',
                                    style: TextStyle(
                                      color: insufficientSpace ? colors.warning : colors.label,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                CupertinoButton(
                                  sizeStyle: CupertinoButtonSize.small,
                                  onPressed: _submitting || widget.files.isEmpty
                                      ? null
                                      : () => setState(() {
                                          _selected = allSelected ? <TaskFile>{} : widget.files.toSet();
                                        }),
                                  child: Text(allSelected ? '取消全选' : '全选'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            GlassButton.custom(
                              height: 48,
                              shape: const LiquidRoundedRectangle(borderRadius: 24),
                              style: GlassButtonStyle.prominent,
                              enabled: canDownload,
                              onTap: _submit,
                              child: _submitting
                                  ? CupertinoActivityIndicator(color: colors.onMutedSurface)
                                  : const Text('开始下载', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
