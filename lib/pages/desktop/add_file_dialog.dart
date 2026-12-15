import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_selector/file_selector.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../components/file_operations.dart';
import '../../engine/download_task_handler.dart';
import '../../engine/models/task_file.dart';
import '../../settings_manager.dart';
import '../../utils/app_colors.dart';
import '../../utils/file_icon.dart';
import '../../utils/format_util.dart';
import 'disk_icon.dart';
import 'file_entry.dart';
import 'name_tooltip.dart';

class DesktopFileDialog extends StatefulWidget {
  const DesktopFileDialog({super.key, required this.source, required this.handler});
  final DownloadTaskHandler handler;
  final XFile source;

  static Future<XFile?> _pick() => openFile(
    acceptedTypeGroups: const [
      XTypeGroup(label: 'Torrent', extensions: ['torrent'], uniformTypeIdentifiers: ['com.bittorrent.torrent']),
    ],
  );

  static Future<void> show(BuildContext context) async {
    try {
      final file = await _pick();
      if (file == null || !context.mounted) return;
      await showCupertinoDialog<void>(
        context: context,
        builder: (_) => DesktopFileDialog(source: file, handler: DownloadTaskHandler.instance),
      );
    } catch (e) {
      if (!context.mounted) return;
      await showCupertinoDialog<void>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: const Text('无法打开种子文件'),
          content: Text('$e'),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('好'))],
        ),
      );
    }
  }

  @override
  State<DesktopFileDialog> createState() => _DesktopFileDialogState();
}

class _DesktopFileDialogState extends State<DesktopFileDialog> {
  late XFile source;
  String? hash, error;
  bool parsing = false, busy = false;
  final selected = <TaskFile>{};
  var root = DesktopFileEntry('', -1);
  String taskName = '';
  late String folder = SettingsManager.instance.effectiveDownloadPath;
  int? availableBytes;

  Future<void> refreshCapacity() async {
    final path = folder;
    if (path.isEmpty) return;
    int? bytes;
    try {
      bytes = await const MethodChannel('leopard/disk_space').invokeMethod<int>('availableBytes', path);
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    if (mounted && folder == path) setState(() => availableBytes = bytes);
  }

  @override
  void initState() {
    super.initState();
    load(widget.source);
    refreshCapacity();
  }

  Future<void> load(XFile file) async {
    setState(() {
      source = file;
      taskName = p.basenameWithoutExtension(file.name);
      parsing = true;
      hash = null;
      error = null;
      selected.clear();
      root = DesktopFileEntry('', -1);
    });
    try {
      final result = await widget.handler.prepareTorrentFile(file.path);
      if (!mounted) return;
      if (result == null || result.files.isEmpty) {
        error = '无法解析种子文件，请重新选择';
        return;
      }
      hash = result.infoHash;
      if (result.name.trim().isNotEmpty) taskName = result.name;
      root = DesktopFileEntry.fromFiles(result.files);
      selected.addAll(root.files);
    } catch (e) {
      error = '解析失败：$e';
    } finally {
      if (mounted) setState(() => parsing = false);
    }
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy || parsing) return;
    setState(() => busy = true);
    try {
      await work();
    } catch (e) {
      error = '操作失败：$e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void submit() => run(() async {
    if (selected.isEmpty || hash == null) return;
    final all = selected.length == root.files.length;
    final indexes = selected.map((f) => f.fileIndex).toSet();
    if (!all && (indexes.length != selected.length || indexes.any((i) => i < 0))) {
      error = '文件索引无效，请重新选择种子文件';
      return;
    }
    final ok = await widget.handler.addTorrentFiles(
      torrentFile: source.path,
      infoHash: hash!,
      fileIndexes: all ? null : (indexes.toList()..sort()),
      savePath: folder,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      error = '添加失败，请检查种子和保存位置';
    }
  });

  void toggle(List<TaskFile> group) {
    if (busy) return;
    setState(() {
      if (group.every(selected.contains)) {
        selected.removeAll(group);
      } else {
        selected.addAll(group);
      }
      error = null;
    });
  }

  Widget check(List<TaskFile> group) {
    final count = group.where(selected.contains).length;
    return CupertinoCheckbox(
      tristate: true,
      value: count == 0
          ? false
          : count == group.length
          ? true
          : null,
      onChanged: busy || group.isEmpty ? null : (_) => toggle(group),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final displayRoot = root.displayRoot;
    final rows = displayRoot.visible().toList();
    final total = selected.fold<int>(0, (n, f) => n + f.totalSize);
    final locked = busy || parsing;
    final canAdd = !locked && selected.isNotEmpty;
    const shape = LiquidRoundedRectangle(borderRadius: 8);
    Widget button(String text, VoidCallback? tap, {double width = 66, bool primary = false, bool outlined = false}) =>
        GlassButton.custom(
          tintColor: outlined ? c.action.withValues(alpha: .12) : null,
          shape: shape,
          width: width,
          height: 30,
          enabled: tap != null,
          onTap: tap ?? () {},
          style: primary ? GlassButtonStyle.prominent : GlassButtonStyle.clear,
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              color: outlined && tap != null
                  ? c.action
                  : primary && tap != null
                  ? CupertinoColors.white
                  : c.label,
            ),
          ),
        );
    Widget? quickSelect(FileCategory? category) {
      final group = category == null ? root.files : root.files.where((f) => FileCategory.of(f) == category).toList();
      if (category != null && group.isEmpty) return null;
      final enabled = !locked && group.isNotEmpty;
      return MergeSemantics(
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: enabled ? () => toggle(group) : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: 24, height: 30, child: check(group)),
                Text(category?.label ?? '全选', style: TextStyle(fontSize: 13, color: enabled ? c.label : c.disabled)),
              ],
            ),
          ),
        ),
      );
    }

    const tableStyle = TextStyle(fontSize: 13);
    // 表头和数据行使用相同的列宽，目录缩进只占用文件名称列。
    Widget columns(Widget name, String type, String size, {bool header = false}) {
      final style = tableStyle.copyWith(
        color: header ? c.label : c.secondary,
        fontWeight: header ? FontWeight.w500 : FontWeight.normal,
      );
      Widget cell(String value, double width) => Container(
        width: width,
        padding: const EdgeInsets.only(left: 10),
        child: Text(value, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
      );
      return Row(
        children: [
          Expanded(child: name),
          cell(type, 76),
          cell(size, 96),
        ],
      );
    }

    Widget row(DesktopFileEntry entry) {
      final extension = p.extension(entry.name);
      final type = entry.directory
          ? '文件夹'
          : extension.length > 1
          ? extension.substring(1).toLowerCase()
          : '—';
      return columns(
        LayoutBuilder(
          builder: (_, box) {
            // 给深层目录保留勾选、图标和文件名的空间。
            final indent = ((entry.depth - displayRoot.depth - 1) * 20.0).clamp(
              0.0,
              (box.maxWidth - 120).clamp(0.0, double.infinity),
            );
            return Row(
              children: [
                SizedBox(width: indent),
                SizedBox(
                  width: 18,
                  child: entry.directory
                      ? CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: Size.zero,
                          onPressed: () => setState(() => entry.expanded = !entry.expanded),
                          child: Icon(
                            entry.expanded ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_right,
                            size: 12,
                            color: c.secondary,
                          ),
                        )
                      : null,
                ),
                SizedBox(width: 26, child: check(entry.files)),
                Expanded(
                  child: CupertinoButton(
                    padding: const EdgeInsets.only(right: 8),
                    minimumSize: Size.zero,
                    onPressed: () =>
                        entry.directory ? setState(() => entry.expanded = !entry.expanded) : toggle(entry.files),
                    child: Row(
                      spacing: 5,
                      children: [
                        FileIcon.build(entry.directory ? 'folder' : FileIcon.kindOf(entry.name), c, size: 17),
                        Expanded(
                          child: DesktopNameTooltip(
                            message: entry.relativePath,
                            child: Text(
                              entry.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tableStyle.copyWith(color: c.label),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        type,
        FormatUtil.size(entry.size),
      );
    }

    return PopScope(
      canPop: !busy,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            width: 640,
            decoration: BoxDecoration(
              color: c.panel,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.separator, width: .5),
              boxShadow: const [BoxShadow(color: Color(0x30000000), blurRadius: 26, offset: Offset(0, 8))],
            ),
            height: MediaQuery.sizeOf(context).height * .78,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: LayoutBuilder(
              builder: (context, box) {
                final content = Column(
                  spacing: 6,
                  children: [
                    GlassContainer(
                      shape: const LiquidRoundedRectangle(borderRadius: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Text(
                            taskName,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: c.label, fontSize: 15, fontWeight: FontWeight.w600),
                          ),
                          Row(
                            spacing: 12,
                            children: [
                              Expanded(
                                child: Text(
                                  parsing
                                      ? '正在解析…'
                                      : hash == null
                                      ? '未能读取任务信息'
                                      : '${root.files.length} 个文件 · 共 ${FormatUtil.size(root.size)}',
                                  style: c.itemMetadataStyle,
                                ),
                              ),
                              DecoratedBox(
                                position: DecorationPosition.foreground,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: (locked ? c.secondary : c.action).withValues(alpha: .42)),
                                ),
                                child: button(
                                  '重新选择',
                                  locked
                                      ? null
                                      : () => run(() async {
                                          final file = await DesktopFileDialog._pick();
                                          if (file != null && mounted) await load(file);
                                        }),
                                  width: 84,
                                  outlined: true,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 1),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: c.elevatedSurface,
                          border: Border.all(color: c.separator, width: .5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: parsing
                            ? const Center(child: CupertinoActivityIndicator())
                            : Column(
                                children: [
                                  SizedBox(
                                    height: 30,
                                    child: columns(
                                      Text(
                                        '文件名称',
                                        style: tableStyle.copyWith(color: c.label, fontWeight: FontWeight.w500),
                                      ),
                                      '类型',
                                      '大小',
                                      header: true,
                                    ),
                                  ),
                                  Expanded(
                                    child: ListView.builder(
                                      itemCount: rows.length,
                                      padding: EdgeInsets.zero,
                                      itemExtent: 28,
                                      itemBuilder: (_, i) => row(rows[i]),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Wrap(
                            spacing: 12,
                            children: [
                              for (final category in [null, ...FileCategory.values]) ?quickSelect(category),
                            ],
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            spacing: 3,
                            children: [
                              Text('已选 ${selected.length} 项 · ${FormatUtil.size(total)}', style: c.itemMetadataStyle),
                              if (availableBytes case final bytes?)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: 4,
                                  children: [
                                    DesktopDiskIcon(size: 15, color: total > bytes ? c.error : c.secondary),
                                    Text(
                                      '可用 ${FormatUtil.size(bytes)}',
                                      style: c.itemMetadataStyle.copyWith(color: total > bytes ? c.error : c.secondary),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(color: c.error, fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 32),
                      onPressed: locked
                          ? null
                          : () => run(() async {
                              final path = await SettingsManager.instance.pickTaskFolder();
                              if (!mounted || path == null) return;
                              setState(() {
                                folder = path;
                                availableBytes = null;
                              });
                              refreshCapacity();
                            }),
                      child: Row(
                        spacing: 10,
                        children: [
                          Text('保存位置', style: c.itemMetadataStyle),
                          Expanded(
                            child: Text(
                              folder,
                              style: c.itemMetadataStyle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Icon(CupertinoIcons.chevron_right, size: 12, color: c.secondary),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      spacing: 10,
                      children: [
                        button('取消', busy ? null : () => Navigator.pop(context)),
                        button('添加任务', canAdd ? submit : null, primary: true, width: 104),
                      ],
                    ),
                  ],
                );
                if (box.maxHeight >= 360) return content;
                return SingleChildScrollView(child: SizedBox(height: 380, child: content));
              },
            ),
          ),
        ),
      ),
    );
  }
}
