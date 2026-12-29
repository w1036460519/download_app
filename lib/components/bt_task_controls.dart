import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../engine/download_engine_binding.dart';
import '../task_status.dart';
import '../torrent_file_page.dart';
import '../utils/app_colors.dart';

/// 移动详情和桌面抽屉共享操作入口。只有用户打开对应面板时才读取文件清单。
class BtTaskControls extends StatelessWidget {
  const BtTaskControls({super.key, required this.detail, this.desktop = false});

  final TaskSnapshot detail;
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    final key = detail.key;
    if (key.keyType != kKeyTypeBt || key.kernelId == null || detail.status == TaskStatus.deleting) {
      return const SizedBox.shrink();
    }
    final c = AppColors(context);
    final style = c.itemMetadataStyle.copyWith(fontSize: desktop ? 13 : 14);
    Widget action(String label, WidgetBuilder dialog) => CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: Size.square(desktop ? 28 : 44),
      onPressed: () => showCupertinoDialog<void>(context: context, builder: dialog),
      child: Text(label, style: style.copyWith(color: c.actionLabel)),
    );
    return Row(
      children: [
        SizedBox(
          width: desktop ? 76 : MediaQuery.textScalerOf(context).scale(84) + 8,
          child: Text('BT 管理', style: style),
        ),
        Expanded(
          child: Wrap(
            spacing: 16,
            children: [
              if (detail.failureKind != 'recovery_blocked') action('选择文件', (_) => BtSelectionDialog(task: key)),
              action('Tracker 设置', (_) => BtTrackerDialog(task: key, announce: detail.announceAfterComplete)),
            ],
          ),
        ),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.busy, required this.child});

  final String title;
  final bool busy;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + MediaQuery.viewInsetsOf(context).bottom),
        child: Center(
          child: Container(
            width: 560,
            constraints: const BoxConstraints(maxHeight: 616),
            decoration: BoxDecoration(color: c.elevatedSurface, borderRadius: BorderRadius.circular(18)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 16, end: 4, top: 4),
                  child: Row(
                    children: [
                      Expanded(child: Text(title, style: c.itemNameStyle.copyWith(fontSize: 17))),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: busy ? null : () => Navigator.pop(context),
                        child: const Icon(CupertinoIcons.xmark, size: 18, semanticLabel: '关闭'),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: AbsorbPointer(absorbing: busy, child: child),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class BtSelectionDialog extends StatefulWidget {
  const BtSelectionDialog({
    super.key,
    required this.task,
    this.load = DownloadEngineBinding.btSelection,
    this.save = DownloadEngineBinding.selectBtFiles,
  });

  final TaskKey task;
  final Future<DwResult<BtSelection>> Function(TaskKey) load;
  final Future<DwResult<void>> Function(BtSelection, Set<int>) save;

  @override
  State<BtSelectionDialog> createState() => _BtSelectionDialogState();
}

class _BtSelectionDialogState extends State<BtSelectionDialog> {
  BtSelection? _layout;
  Set<TaskFile> _selected = {};
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final result = await widget.load(widget.task);
    if (!mounted) return;
    setState(() {
      _layout = result.data;
      if (_layout case final layout?) {
        _selected = layout.files.where((file) => file.selected == true).toSet();
      } else {
        _error = result.message;
      }
    });
  }

  Future<void> _save() async {
    if (_busy || _selected.isEmpty) return;
    setState(() => _busy = true);
    final result = await widget.save(_layout!, _selected.map((file) => file.fileIndex).toSet());
    if (!mounted) return;
    if (result.isSuccess) {
      // 正常的任务事件会带来新的文件映射，不能再用本页旧清单更新详情。
      Navigator.pop(context);
      return;
    }
    setState(() {
      _busy = false;
      _error = '${result.message}。请重新打开文件清单确认选择。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final files = _layout?.files;
    final changed = files?.any((file) => file.selected != _selected.contains(file)) == true;
    return _Panel(
      title: '选择下载文件',
      busy: _busy,
      child: files == null
          ? Center(
              child: _error == null ? const CupertinoActivityIndicator() : Text(_error!, style: c.itemMetadataStyle),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text('取消勾选会保留已下载的文件。删除任务及文件时会一并清理。', style: c.itemMetadataStyle),
                ),
                Expanded(
                  child: TorrentFilePage(
                    files: files,
                    selected: _selected,
                    showSelectionCount: true,
                    onSelectionChanged: (files) => setState(() => _selected = files),
                    onFileTap: (file) => setState(() {
                      if (!_selected.remove(file)) _selected.add(file);
                    }),
                  ),
                ),
                if (_error case final error?) Text(error, style: c.itemMetadataStyle.copyWith(color: c.error)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(child: Text('已选 ${_selected.length} / ${files.length} 项', style: c.itemMetadataStyle)),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: !_busy && changed && _selected.isNotEmpty ? _save : null,
                        child: Text(_busy ? '保存中…' : '保存选择'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class BtTrackerDialog extends StatefulWidget {
  const BtTrackerDialog({
    super.key,
    required this.task,
    required this.announce,
    this.save = DownloadEngineBinding.updateBtTrackers,
  });

  final TaskKey task;
  final bool? announce;
  final Future<DwResult<TrackerUpdate>> Function(TaskKey, List<String>, bool?) save;

  @override
  State<BtTrackerDialog> createState() => _BtTrackerDialogState();
}

class _BtTrackerDialogState extends State<BtTrackerDialog> {
  final _input = TextEditingController();
  late bool? _saved = widget.announce;
  late bool? _announce = _saved;
  bool _busy = false;
  bool _hasUrls = false;
  String? _message;
  bool _failed = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final urls = _input.text.split(RegExp(r'\r\n?|\n')).map((line) => line.trim()).where((s) => s.isNotEmpty).toList();
    final announce = _announce == _saved ? null : _announce;
    if (urls.isEmpty && announce == null) return;
    setState(() => _busy = true);
    final result = await widget.save(widget.task, urls, announce);
    if (!mounted) return;
    setState(() {
      _busy = false;
      final update = result.data;
      _failed = update == null || update.rejected;
      _message = update?.summary ?? result.message;
      if (update == null) return;
      _announce = _saved = update.announce;
      if (!update.rejected) {
        _input.clear();
        _hasUrls = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final changed = _hasUrls || _announce != _saved;
    return _Panel(
      title: 'Tracker 设置',
      busy: _busy,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              children: [
                Expanded(child: Text('完成后继续定期通告', style: c.itemNameStyle)),
                CupertinoSlidingSegmentedControl<bool>(
                  groupValue: _announce,
                  children: const {true: Text('开启'), false: Text('关闭')},
                  onValueChanged: (v) {
                    if (!_busy && v != null) setState(() => _announce = v);
                  },
                ),
              ],
            ),
            Text('关闭后不影响 Peer 分享和 DHT。', style: c.itemMetadataStyle),
            CupertinoTextField(
              controller: _input,
              minLines: 2,
              maxLines: 4,
              enabled: !_busy,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              placeholder: '追加 Tracker，每行一个地址',
              style: c.itemNameStyle,
              onChanged: (text) {
                final filled = text.trim().isNotEmpty;
                if (_hasUrls != filled) setState(() => _hasUrls = filled);
              },
            ),
            Text('仅追加新地址，私有种子不接受外部站点。', style: c.itemMetadataStyle),
            if (_message case final message?)
              Semantics(
                liveRegion: true,
                child: Text(message, style: c.itemMetadataStyle.copyWith(color: _failed ? c.error : c.success)),
              ),
            CupertinoButton.filled(onPressed: changed && !_busy ? _save : null, child: Text(_busy ? '保存中…' : '保存更改')),
          ],
        ),
      ),
    );
  }
}
