import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:path/path.dart' as p;

import '../../components/browser_file_deletion.dart';
import '../../engine/models/task_file.dart';
import '../../settings_manager.dart';
import '../../utils/app_colors.dart';
import '../../utils/file_icon.dart';
import '../../utils/format_util.dart';
import 'action_button.dart';
import 'browser_tree.dart';
import 'delete_tasks_dialog.dart';
import 'folder_picker.dart';
import 'feedback.dart';
import 'hover_row.dart';
import 'name_tooltip.dart';
import 'task_toolbar.dart';

class DesktopFileBrowser extends StatefulWidget {
  const DesktopFileBrowser({super.key});

  @override
  State<DesktopFileBrowser> createState() => _DesktopFileBrowserState();
}

class _DesktopFileBrowserState extends State<DesktopFileBrowser> {
  final settings = SettingsManager.instance;
  final tree = BrowserTree();
  final search = TextEditingController();
  final scroll = ScrollController();
  bool busy = false;
  int selected = 0;

  void selectionChanged() {
    if (selected != tree.selectionCount) setState(() => selected = tree.selectionCount);
  }

  @override
  void initState() {
    super.initState();
    tree.addListener(selectionChanged);
    tree.open(settings.browserPath);
  }

  @override
  void dispose() {
    tree.dispose();
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> change({bool pick = false, String? path}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (pick) {
        if (!await settings.pickBrowserRoot()) return;
      } else {
        await settings.refreshBrowserRoots(select: path);
      }
      if (!mounted) return;
      final refresh = !pick && path == null && tree.root?.file.fullPath == settings.browserPath;
      if (!refresh) {
        search.clear();
        tree.search('');
        if (scroll.hasClients) scroll.jumpTo(0);
      }
      tree.open(settings.browserPath, refresh: refresh);
    } catch (error) {
      if (mounted) desktopError(context, '无法打开目录', error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> deleteFiles(List<TaskFile> files) async {
    final root = tree.root?.file.fullPath;
    final resolvedRoot = tree.resolvedRoot;
    if (root == null || resolvedRoot == null || busy || files.isEmpty) return;
    final targets = deletionTargets(files);
    setState(() => busy = true);
    try {
      final permanent = await permanentDeletePaths(targets);
      if (!mounted) return;
      final confirmed = await confirmDesktopFileDeletion(context, files.length, permanent: permanent.isNotEmpty);
      if (!mounted || confirmed != true) return;
      final failures = await deleteBrowserFiles(root, targets, resolvedRoot: resolvedRoot, permanent: permanent);
      if (!mounted) return;
      await tree.open(root, refresh: true);
      if (failures.isNotEmpty && mounted) {
        final message = failures.length == targets.length ? '删除失败' : '${failures.length} 项删除失败';
        desktopError(context, message, failures.take(5).join('\n'));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget checkbox(BrowserNode? node) {
    final enabled = !busy && (node == null ? tree.canSelect : tree.selectable(node));
    return CupertinoCheckbox(
      semanticLabel: node == null ? '全选当前文件' : '选择${node.file.name}',
      tapTargetSize: const Size(32, 32),
      tristate: node == null,
      value: node == null ? tree.checkAll : tree.checked(node),
      onChanged: !enabled
          ? null
          : (_) {
              if (node == null) {
                tree.selectAll(tree.checkAll != true);
              } else {
                tree.select(node);
              }
            },
    );
  }

  Widget button(
    AppColors c,
    IconData icon,
    String title,
    double width,
    VoidCallback action, {
    bool primary = false,
    bool destructive = false,
  }) {
    final color = primary
        ? c.onFilledAction
        : destructive
        ? c.destructive
        : c.label;
    return GlassButton.custom(
      quality: GlassQuality.premium,
      shape: const LiquidRoundedRectangle(borderRadius: 8),
      height: 32,
      width: width,
      style: primary ? GlassButtonStyle.prominent : GlassButtonStyle.clear,
      enabled: !busy,
      onTap: action,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          Icon(icon, size: 14, color: color),
          Text(title, style: TextStyle(fontSize: 13, color: color)),
        ],
      ),
    );
  }

  Widget header(TaskSortMode mode, String title) => _SortHeader(
    title: title,
    right: mode == TaskSortMode.size,
    ascending: tree.sort == mode ? tree.ascending : null,
    onTap: () => setState(() => tree.toggleSort(mode)),
  );

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    return LayoutBuilder(
      builder: (_, box) {
        final pad = box.maxWidth >= 760 ? 20.0 : 10.0;
        return Padding(
          padding: EdgeInsets.fromLTRB(pad, 16, pad, 10),
          child: Column(
            children: [
              GlassBackdropGroup.hoisted(
                backdrop: const SizedBox.shrink(),
                overlay: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: selected == 0
                          ? DesktopFolderPicker(
                              current: settings.browserPath,
                              paths: settings.browserPaths,
                              enabled: !busy,
                              onPick: () => change(pick: true),
                              onSelect: (path) => change(path: path),
                            )
                          : const SizedBox.shrink(),
                    ),
                    SizedBox(
                      width: (box.maxWidth * .28).clamp(142.0, 260.0),
                      child: ValueListenableBuilder(
                        valueListenable: search,
                        builder: (_, value, child) => desktopSearchField(c, search, tree.search, '搜索文件'),
                      ),
                    ),
                    button(c, CupertinoIcons.refresh, '刷新', 70, () => change()),
                    if (selected == 0)
                      button(c, CupertinoIcons.folder_badge_plus, '打开目录', 102, () => change(pick: true), primary: true)
                    else ...[
                      button(c, CupertinoIcons.xmark, '取消选择', 94, () => tree.selectAll(false)),
                      button(
                        c,
                        CupertinoIcons.trash,
                        '删除 $selected 项',
                        100 + selected.toString().length * 7.0,
                        () => deleteFiles(tree.selection),
                        destructive: true,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              columns(
                c,
                header(TaskSortMode.name, '名称'),
                header(TaskSortMode.addedTime, '修改时间'),
                header(TaskSortMode.size, '大小'),
                header: true,
              ),
              Container(height: .5, color: c.separator),
              Expanded(
                child: ListenableBuilder(
                  listenable: tree,
                  builder: (_, child) {
                    final root = tree.root;
                    if (root?.loading == true) return const Center(child: CupertinoActivityIndicator());
                    if (tree.rows.isEmpty) {
                      final message = root == null
                          ? '打开目录以浏览文件'
                          : root.failed
                          ? '目录不可用，请刷新或重新打开'
                          : search.text.trim().isNotEmpty
                          ? '没有匹配的文件'
                          : '此目录为空';
                      return Center(
                        child: Text(message, style: TextStyle(fontSize: 13, color: c.secondary)),
                      );
                    }
                    return ListView.builder(
                      controller: scroll,
                      primary: false,
                      itemExtent: 38,
                      itemCount: tree.rows.length,
                      itemBuilder: (_, i) => row(c, tree.rows[i]),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget columns(AppColors c, Widget name, Widget time, Widget size, {bool header = false, BrowserNode? node}) =>
      DefaultTextStyle(
        style: TextStyle(color: c.secondary, fontSize: 12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SizedBox(
            height: header ? 32 : 38,
            child: Row(
              spacing: 10,
              children: [
                SizedBox(
                  width: 32,
                  child: header
                      ? ListenableBuilder(listenable: tree, builder: (_, child) => checkbox(null))
                      : checkbox(node!),
                ),
                Expanded(child: name),
                SizedBox(width: 136, child: time),
                SizedBox(width: 78, child: size),
              ],
            ),
          ),
        ),
      );

  Widget row(AppColors c, BrowserNode node) {
    final f = node.file;
    final folder = f.isDirectory;
    final info = node.failed
        ? '无法读取'
        : node.empty
        ? '空目录'
        : '';
    return DesktopHoverRow(
      key: ValueKey(f.fullPath),
      selected: tree.checked(node),
      onTap: !busy && folder ? () => tree.toggle(node) : null,
      builder: (hover) => columns(
        c,
        LayoutBuilder(
          builder: (_, box) => Padding(
            padding: EdgeInsets.only(left: (node.depth * 17.0).clamp(0.0, box.maxWidth * .45)),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  child: node.loading
                      ? const CupertinoActivityIndicator(radius: 6)
                      : folder
                      ? Icon(
                          node.expanded ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_right,
                          size: 12,
                          color: c.secondary,
                        )
                      : null,
                ),
                SizedBox(
                  width: 24,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FileIcon.build(
                      folder ? 'folder' : FileIcon.kindForExtension(p.extension(f.name)),
                      c,
                      size: 17,
                      expanded: node.expanded,
                    ),
                  ),
                ),
                Expanded(
                  child: DesktopNameTooltip(
                    message: f.fullPath,
                    child: Text(
                      f.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: c.label),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Text(DateTime.fromMillisecondsSinceEpoch(f.modifiedAtMs!).toString().substring(0, 16)),
        hover && !busy
            ? Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 6,
                children: [
                  DesktopOpenAction(isDirectory: folder, resolvePath: () => f.fullPath).button(context),
                  DesktopActionButton(
                    icon: CupertinoIcons.trash,
                    label: folder ? '删除文件夹' : '删除文件',
                    hoverColor: c.destructive,
                    onPressed: tree.selectable(node) ? () => deleteFiles([f]) : null,
                  ),
                ],
              )
            : Text(folder ? info : FormatUtil.size(f.totalSize), textAlign: TextAlign.right),
        node: node,
      ),
    );
  }
}

class _SortHeader extends StatefulWidget {
  const _SortHeader({required this.title, required this.right, required this.ascending, required this.onTap});

  final String title;
  final bool right;
  final bool? ascending;
  final VoidCallback onTap;

  @override
  State<_SortHeader> createState() => _SortHeaderState();
}

class _SortHeaderState extends State<_SortHeader> {
  bool hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final ascending = widget.ascending;
    final color = ascending != null || hovered ? c.label : c.secondary;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() => hovered = false),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: hovered ? c.label.withValues(alpha: .07) : null,
          borderRadius: BorderRadius.circular(6),
          boxShadow: hovered
              ? [
                  BoxShadow(
                    color: CupertinoColors.black.withValues(alpha: .08),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Semantics(
          selected: ascending != null,
          value: ascending == null
              ? null
              : ascending
              ? '升序'
              : '降序',
          child: CupertinoButton(
            minimumSize: const Size(0, 32),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            onPressed: widget.onTap,
            child: Row(
              mainAxisAlignment: widget.right ? MainAxisAlignment.end : MainAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  widget.title,
                  style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w500),
                ),
                if (ascending != null)
                  Icon(ascending ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down, size: 12, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
