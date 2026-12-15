part of '../../download_compact_page.dart';

extension _DesktopSortLabel on TaskSortMode {
  String get desktopLabel => this == TaskSortMode.addedTime ? '时间' : description;
}

extension _DesktopTasks on _DownloadCompactPageState {
  Widget _desktop(BuildContext context, List<DownloadTask> tasks) {
    final c = AppColors(context);
    final all = TaskManager.instance.tasks;
    const filters = DownloadFilterEnum.values;
    final labels = filters.map((filter) {
      final count = all.where(filter.matches).length;
      return count == 0 ? filter.text : '${filter.text} $count';
    }).toList();
    Future<void> inspect(DownloadTask task, {bool files = false}) async {
      if (_inspected != null) return;
      _updateDesktop(() => _inspected = task);
      try {
        await DesktopDrawer.show(
          context,
          barrierLabel: '关闭任务详情',
          builder: (context) =>
              DownloadDetailPage(task: task, openFiles: files, onCollapse: () => Navigator.of(context).pop()),
        );
      } finally {
        if (mounted) _updateDesktop(() => _inspected = null);
      }
    }

    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 760;
        return Padding(
          padding: EdgeInsets.fromLTRB(wide ? 20 : 10, 16, wide ? 20 : 10, 10),
          child: Column(
            children: [
              DesktopTaskToolbar(
                controller: _searchController,
                onSearch: (v) => _updateDesktop(() => _query = v.trim().toLowerCase()),
                onPause: all.any((t) => _canOperateTask(t, _TaskOperation.pause))
                    ? () => _pauseTasks(all.toSet())
                    : null,
                onResume: all.any((t) => _canOperateTask(t, _TaskOperation.resume))
                    ? () => _resumeTasks(all.toSet())
                    : null,
              ),
              Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: GlassSegmentedControl.scrollable(
                          // Glass 会缓存各项宽度，数量变化后需要按新文字重新测量。
                          key: ValueKey(labels.join('|')),
                          height: 30,
                          borderRadius: 8,
                          indicatorBorderRadius: 6,
                          labelPadding: const EdgeInsets.symmetric(horizontal: 14),
                          selectedTextStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          unselectedTextStyle: const TextStyle(fontSize: 13),
                          segments: [for (final label in labels) GlassSegment(label: label)],
                          selectedIndex: _selectedFilterEnum.index,
                          onSegmentSelected: (i) => _updateDesktop(() => _selectedFilterEnum = filters[i]),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  GlassPopover(
                    showArrow: true,
                    arrowEdge: GlassPopoverArrowEdge.top,
                    popoverWidth: 160,
                    popoverBorderRadius: 10,
                    trigger: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          SettingsManager.instance.sortAscending ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down,
                          size: 15,
                          color: c.label,
                        ),
                        const SizedBox(width: 4),
                        Text('按${_sortMode.desktopLabel}排序', style: c.itemNameStyle.copyWith(fontSize: 13)),
                      ],
                    ),
                    contentBuilder: (_, close) => Padding(
                      padding: const EdgeInsets.all(4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final mode in _DownloadCompactPageState._sortOptions)
                            _buildSortMenuItem(mode, close: close),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 34, child: _taskColumns(c, box.maxWidth)),
              GlassDivider(height: .5, color: c.separator),
              Expanded(
                child: tasks.isEmpty
                    ? Center(child: Text(_query.isEmpty ? '暂无任务' : '没有匹配的任务', style: c.itemNameStyle))
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 10),
                        itemCount: tasks.length,
                        itemBuilder: (context, i) {
                          final task = tasks[i];
                          return ChangeNotifierProvider.value(
                            key: ObjectKey(task),
                            value: task,
                            child: _desktopRow(
                              c,
                              task,
                              task == _inspected,
                              box.maxWidth,
                              () => inspect(task),
                              () => inspect(task, files: true),
                            ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 10),
              GlassContainer(
                shape: const LiquidRoundedSuperellipse(borderRadius: 16),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: RepaintBoundary(
                  child: ValueListenableBuilder(
                    valueListenable: _transfer,
                    builder: (context, v, _) {
                      final count = v.count + v.resolving;
                      Widget item(Widget icon, String text) =>
                          Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: [icon, Text(text)]);

                      return DefaultTextStyle(
                        style: c.itemMetadataStyle.copyWith(color: c.label, fontSize: 13),
                        child: IconTheme(
                          data: IconThemeData(size: 16, color: c.secondary),
                          child: Row(
                            spacing: 16,
                            children: [
                              item(
                                Icon(CupertinoIcons.circle_fill, color: count > 0 ? c.uploadData : c.secondary),
                                count == 0 ? '暂无传输任务' : '$count 个任务正在传输',
                              ),
                              Expanded(
                                child: Wrap(
                                  alignment: WrapAlignment.end,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 16,
                                  runSpacing: 6,
                                  children: [
                                    item(
                                      const Icon(CupertinoIcons.clock, semanticLabel: '剩余时间'),
                                      v.download > 0 && v.remaining > 0
                                          ? FormatUtil.eta(remainingBytes: v.remaining, bytesPerSec: v.download)
                                          : '—',
                                    ),
                                    item(
                                      const Icon(CupertinoIcons.arrow_down, semanticLabel: '下载速度'),
                                      v.count > 0 ? FormatUtil.speed(v.download) : '—',
                                    ),
                                    item(
                                      const Icon(CupertinoIcons.arrow_up, semanticLabel: '上传速度'),
                                      v.count > 0 ? FormatUtil.speed(v.upload) : '—',
                                    ),
                                    item(
                                      DesktopDiskIcon(color: c.secondary),
                                      '可用 ${v.free == null ? '—' : FormatUtil.size(v.free!)}',
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // 表头和任务行共用列宽与显示条件，窄窗口将已下载和总大小分两行展示。
  Widget _taskColumns(
    AppColors c,
    double width, {
    Widget? name,
    Widget? status,
    Widget? progress,
    Widget? size,
    Widget? eta,
    Widget? actions,
    VoidCallback? inspect,
  }) {
    final compact = width < 680;
    final headerStyle = TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.secondary);
    Widget cell(String label, Widget? content) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: Center(child: content ?? Text(label, style: headerStyle)),
    );
    final data = Row(
      children: [
        Expanded(flex: 3, child: cell('任务名称', name)),
        SizedBox(width: compact ? 86 : 104, child: cell('状态', status)),
        SizedBox(width: compact ? 104 : 184, child: cell('大小', size)),
        SizedBox(width: (width * .16).clamp(124.0, 168.0), child: cell('进度', progress)),
        if (width >= 900) SizedBox(width: 106, child: cell('剩余时间', eta)),
      ],
    );
    return Row(
      children: [
        Expanded(
          child: inspect == null ? data : CupertinoButton(padding: EdgeInsets.zero, onPressed: inspect, child: data),
        ),
        SizedBox(width: 82, child: actions ?? cell('操作', null)),
      ],
    );
  }

  Widget _desktopRow(
    AppColors c,
    DownloadTask task,
    bool selected,
    double width,
    VoidCallback inspect,
    VoidCallback openFiles,
  ) {
    final active = task.taskStatus == TaskStatus.downloading;
    final done = task.taskStatus == TaskStatus.completed;
    final secondary = c.itemMetadataStyle.copyWith(fontSize: 13);
    final sizeSeparator = width < 680 ? ' /\n' : ' / ';
    // 按各列实际展示的值刷新，避免下载进度变化时连带重绘操作按钮。
    Widget live<T>(T Function(DownloadTask) select, Widget Function(T) build) =>
        RepaintBoundary(child: Builder(builder: (context) => build(context.select(select))));

    final failed = task.taskStatus == TaskStatus.error || task.taskStatus == TaskStatus.fail;
    // 行内按钮和右键菜单使用同一组操作，保留原来的网络检查和删除确认。
    final ({IconData icon, String label, VoidCallback run})? transfer;
    if (_canOperateTask(task, _TaskOperation.pause)) {
      transfer = (icon: CupertinoIcons.pause, label: '暂停下载', run: () => _pauseTasks({task}));
    } else if (_canOperateTask(task, _TaskOperation.resume)) {
      transfer = (icon: CupertinoIcons.cloud_download, label: '继续下载', run: () => _resumeTasks({task}));
    } else {
      transfer = null;
    }
    final primary = done ? (icon: CupertinoIcons.folder, label: '查看任务文件', run: openFiles) : transfer;
    final VoidCallback? remove = _canDeleteTask(task) ? () => _deleteTasks({task}) : null;
    final row = Container(
      height: 62,
      decoration: BoxDecoration(
        color: selected ? c.selectedControl : null,
        borderRadius: selected ? BorderRadius.circular(12) : null,
        border: selected ? null : Border(bottom: BorderSide(color: c.separator, width: .5)),
      ),
      child: _taskColumns(
        c,
        width,
        inspect: inspect,
        name: Row(
          spacing: 10,
          children: [
            if (width >= 580)
              FileIcon.build(task.isDirectory ? 'folder' : FileIcon.kindForExtension(task.extension), c, size: 34),
            Expanded(
              child: DesktopNameTooltip(
                message: task.name,
                child: Text(
                  task.name,
                  style: c.itemNameStyle.copyWith(fontSize: 14),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        status: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 5,
          children: [
            Icon(
              done ? CupertinoIcons.check_mark_circled_solid : CupertinoIcons.circle_fill,
              size: done ? 13 : 9,
              color: done
                  ? c.uploadData
                  : active
                  ? c.action
                  : failed
                  ? c.error
                  : c.disabled,
            ),
            Flexible(
              child: Text(
                done
                    ? '已完成'
                    : task.taskStatus == TaskStatus.paused
                    ? '已暂停'
                    : task.taskStatus.description,
                style: failed ? secondary.copyWith(color: c.error) : secondary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        size: live(
          (t) => done
              ? FormatUtil.size(t.totalSize)
              : '${FormatUtil.size(t.totalDone)}$sizeSeparator${FormatUtil.size(t.totalSize)}',
          (text) => FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(text, textAlign: TextAlign.center, style: secondary),
          ),
        ),
        progress: live(
          (t) => (
            done ? 1.0 : FormatUtil.taskFraction(t.progress),
            active && t.downloadRate > 0 ? FormatUtil.speed(t.downloadRate) : '',
          ),
          (data) {
            final (progress, speed) = data;
            final progressInfo = [
              if (speed.isNotEmpty) speed,
              if (done) '100%' else if (progress != null) FormatUtil.taskProgress(progress),
            ].join(' · ');
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 5,
              children: [
                Semantics(
                  label: '下载进度',
                  value: progress == null ? '未知' : FormatUtil.taskProgress(progress),
                  child: CupertinoLinearActivityIndicator(
                    height: 4,
                    progress: progress ?? 0,
                    color: active || done ? c.action : c.disabled,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(progressInfo, textAlign: TextAlign.left, style: secondary.copyWith(fontSize: 12)),
                ),
              ],
            );
          },
        ),
        eta: width < 900
            ? null
            : live(
                (t) => active
                    ? FormatUtil.eta(remainingBytes: t.totalSize - t.totalDone, bytesPerSec: t.downloadRate)
                    : '—',
                (text) => Text(text, style: secondary),
              ),
        actions: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (primary != null) ...[
              _TaskActionButton(icon: primary.icon, label: primary.label, hoverColor: c.action, onPressed: primary.run),
              SizedBox(height: 14, child: GlassDivider.vertical(thickness: 1, color: c.separator)),
            ] else
              const SizedBox(width: 39),
            _TaskActionButton(icon: CupertinoIcons.trash, label: '删除任务', hoverColor: c.destructive, onPressed: remove),
          ],
        ),
      ),
    );
    if (task.taskStatus == TaskStatus.deleting) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: (details) {
        final link = task.key?.keyType == kKeyTypeHttp ? task.taskId : task.latestSnapshot?.magnetLink ?? '';
        Widget item(IconData icon, String title, VoidCallback run, {bool destructive = false}) =>
            GlassContextMenuAction(
              height: 34,
              icon: Icon(icon, size: 16),
              isDestructive: destructive,
              onPressed: () {
                // 菜单打开期间任务可能已被移除，不能操作同名的新任务。
                final key = task.key;
                if (mounted && key != null && TaskManager.instance[key] == task) run();
              },
              child: Text(title, style: const TextStyle(fontSize: 13)),
            );
        showGlassContextMenu<void>(
          context: context,
          targetRect: details.globalPosition & const Size.square(1),
          menuWidth: 184,
          borderRadius: 10,
          enableHaptics: false,
          actions: [
            if (transfer != null) item(transfer.icon, transfer.label, transfer.run),
            item(CupertinoIcons.folder, '查看任务文件', openFiles),
            if (link.isNotEmpty) item(CupertinoIcons.link, '复制下载链接', () => _copyLink(link)),
            if (remove != null) item(CupertinoIcons.trash, '删除任务', remove, destructive: true),
          ],
        );
      },
      child: row,
    );
  }

  Future<void> _copyLink(String link) async {
    try {
      await Clipboard.setData(ClipboardData(text: link));
      if (mounted) GlassToast.show(context, message: '已复制下载链接');
    } on PlatformException {
      if (mounted) GlassToast.show(context, message: '复制失败');
    }
  }
}

class _TaskActionButton extends StatefulWidget {
  const _TaskActionButton({required this.icon, required this.label, required this.hoverColor, required this.onPressed});

  final IconData icon;
  final String label;
  final Color hoverColor;
  final VoidCallback? onPressed;

  @override
  State<_TaskActionButton> createState() => _TaskActionButtonState();
}

class _TaskActionButtonState extends State<_TaskActionButton> {
  bool hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final enabled = widget.onPressed != null;
    final button = GlassIconButton(
      size: 38,
      iconSize: 18,
      shape: GlassIconButtonShape.roundedSquare,
      borderRadius: 7,
      style: GlassButtonStyle.clear,
      semanticLabel: widget.label,
      icon: Icon(
        widget.icon,
        color: !enabled
            ? c.disabled
            : hovered
            ? widget.hoverColor
            : c.secondary,
      ),
      onPressed: widget.onPressed,
    );
    if (!enabled) return button;
    return MouseRegion(
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() => hovered = false),
      child: DesktopNameTooltip.action(key: ValueKey(widget.label), message: widget.label, child: button),
    );
  }
}
