part of '../../download_compact_page.dart';

extension _DesktopSortLabel on TaskSortMode {
  String get desktopLabel => this == TaskSortMode.addedTime ? '时间' : description;
}

extension _DesktopTasks on _DownloadCompactPageState {
  static const _rowHeight = 56.0;

  Widget _desktop(BuildContext context, List<DownloadTask> tasks) {
    final c = AppColors(context);
    final selectable = tasks.where(_canDeleteTask).toSet();
    final checked = selectable.intersection(_selectedTasks);
    final checkAll = checked.length == selectable.length && checked.isNotEmpty;
    final all = TaskManager.instance.tasks;
    const filters = DownloadFilterEnum.values;
    final labels = filters.map((filter) {
      final count = all.where(filter.matches).length;
      return count == 0 ? filter.text : '${filter.text} $count';
    }).toList();
    Future<void> inspect(DownloadTask task, {bool files = false}) async {
      if (_inspected != null) return;
      RenderDiagnostics.mark('dialog.task');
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
          // 工具栏、排序和底栏都在同一平面，浮动菜单仍由独立的 Overlay 绘制。
          child: GlassBackdropGroup.hoisted(
            backdrop: const SizedBox.shrink(),
            overlay: Column(
              children: [
                RepaintBoundary(
                  child: DesktopTaskToolbar(
                    controller: _searchController,
                    onSearch: (v) => _updateDesktop(() {
                      _selectedTasks.clear();
                      _query = v.trim().toLowerCase();
                    }),
                    onPause: all.any((t) => _canOperateTask(t, _TaskOperation.pause))
                        ? () => _pauseTasks(all.toSet())
                        : null,
                    onResume: all.any((t) => _canOperateTask(t, _TaskOperation.resume))
                        ? () => _resumeTasks(all.toSet())
                        : null,
                  ),
                ),
                const SizedBox(height: 6),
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
                            onSegmentSelected: (i) => _updateDesktop(() {
                              _selectedTasks.clear();
                              _selectedFilterEnum = filters[i];
                            }),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (checked.isNotEmpty) ...[
                      _listButton(CupertinoIcons.xmark, '取消选择', c.label, _exitSelectMode),
                      const SizedBox(width: 8),
                      _listButton(
                        CupertinoIcons.trash,
                        '删除 ${checked.length} 项',
                        c.destructive,
                        () => _deleteTasks(checked),
                        width: null,
                      ),
                    ] else
                      GlassMenu(
                        menuSemanticLabel: '排序方式',
                        menuWidth: 160,
                        menuBorderRadius: 10,
                        itemBorderRadius: 6,
                        autoAdjustToScreen: true,
                        triggerBuilder: (_, toggle) => _listButton(
                          SettingsManager.instance.sortAscending ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down,
                          '按${_sortMode.desktopLabel}排序',
                          c.label,
                          () {
                            RenderDiagnostics.mark('menu.sort');
                            toggle();
                          },
                          width: 108,
                        ),
                        items: [for (final mode in _DownloadCompactPageState._sortOptions) _buildSortMenuItem(mode)],
                      ),
                  ],
                ),
                SizedBox(
                  height: 32,
                  child: _taskColumns(
                    c,
                    box.maxWidth,
                    selection: _selectionCell(
                      '全选当前任务',
                      checked.isEmpty
                          ? false
                          : checkAll
                          ? true
                          : null,
                      selectable.isEmpty
                          ? null
                          : () => _updateDesktop(() {
                              _selectedTasks.clear();
                              if (!checkAll) _selectedTasks.addAll(selectable);
                            }),
                    ),
                  ),
                ),
                GlassDivider(height: .5, color: c.separator),
                Expanded(
                  child: tasks.isEmpty
                      ? Center(child: Text(_query.isEmpty ? '暂无任务' : '没有匹配的任务', style: c.itemNameStyle))
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 10),
                          itemExtent: _rowHeight,
                          itemCount: tasks.length,
                          itemBuilder: (context, i) {
                            final task = tasks[i];
                            return ChangeNotifierProvider.value(
                              key: ObjectKey(task),
                              value: task,
                              child: _desktopRow(
                                c,
                                task,
                                checked.contains(task),
                                box.maxWidth,
                                () => inspect(task),
                                () => inspect(task, files: true),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 10),
                RepaintBoundary(child: _transferBar(c, wide: wide)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _transferBar(AppColors c, {required bool wide}) {
    return GlassContainer(
      quality: GlassQuality.premium,
      settings: LiquidGlassSettings.clear(context),
      shape: const LiquidRoundedRectangle(borderRadius: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: RepaintBoundary(
        child: ValueListenableBuilder(
          valueListenable: _transfer,
          builder: (context, v, _) {
            final status = _transferStatus(v.count, v.resolving);
            final active = v.count > 0 || v.resolving > 0;
            final space = v.space.bytes == null ? '—' : FormatUtil.size(v.space.bytes!);
            // 桌面上单个任务可以改存到其他磁盘。悬停时指明数字对应的目录。
            final spaceHint = v.space.directory.isEmpty ? '可用空间 $space' : '${v.space.directory} · 可用 $space';
            final eta = v.download > 0 && v.remaining > 0
                ? FormatUtil.eta(remainingBytes: v.remaining, bytesPerSec: v.download)
                : '—';
            Widget metric(Widget icon, String title, String value, {String? hint}) => Flexible(
              child: DesktopNameTooltip.action(
                message: hint ?? '$title $value',
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      icon,
                      if (wide) Text(title, style: c.itemMetadataStyle),
                      Text(
                        value,
                        maxLines: 1,
                        style: c.itemMetadataStyle.copyWith(color: c.label, fontSize: 13, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ),
            );
            final disk = DesktopDiskIcon(color: c.secondary, size: 15);
            return Row(
              spacing: wide ? 16 : 8,
              children: [
                Expanded(
                  flex: v.count == 0 ? 3 : 2,
                  child: Row(
                    spacing: 7,
                    children: [
                      Icon(CupertinoIcons.circle_fill, size: 9, color: active ? c.success : c.secondary),
                      Flexible(
                        child: Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: c.itemNameStyle.copyWith(fontSize: 13, color: active ? c.label : c.secondary),
                        ),
                      ),
                    ],
                  ),
                ),
                if (v.count > 0) ...[
                  metric(
                    Icon(CupertinoIcons.arrow_down, size: 15, color: c.downloadData),
                    '下载',
                    FormatUtil.speed(v.download),
                  ),
                  metric(
                    Icon(CupertinoIcons.arrow_up, size: 15, color: c.uploadData),
                    '上传',
                    FormatUtil.speed(v.upload),
                  ),
                  metric(Icon(CupertinoIcons.clock, size: 15, color: c.secondary), '预计剩余', eta),
                  Container(width: .5, height: 16, color: c.separator),
                  metric(disk, '可用空间', space, hint: spaceHint),
                ] else
                  DesktopNameTooltip.action(
                    message: spaceHint,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 5,
                      children: [
                        disk,
                        Text('可用 $space', style: c.itemMetadataStyle),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _listButton(IconData icon, String label, Color color, VoidCallback onTap, {double? width = 94}) {
    return GlassButton.custom(
      quality: GlassQuality.premium,
      shape: const LiquidRoundedRectangle(borderRadius: 8),
      height: 32,
      width: width,
      style: GlassButtonStyle.clear,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: width == null ? 14 : 0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            Icon(icon, size: 14, color: color),
            Text(label, style: TextStyle(fontSize: 13, color: color)),
          ],
        ),
      ),
    );
  }

  // 整列都可以勾选，任务详情的点击区域从名称列开始。
  Widget _selectionCell(String label, bool? value, VoidCallback? toggle) {
    return CupertinoCheckbox(
      semanticLabel: label,
      tapTargetSize: const Size(32, _rowHeight),
      tristate: true,
      value: value,
      onChanged: toggle == null ? null : (_) => toggle(),
    );
  }

  // 表头和任务行共用列宽与显示条件，状态列为动态信息预留空间。
  Widget _taskColumns(
    AppColors c,
    double width, {
    required Widget selection,
    Widget? name,
    Widget? status,
    Widget? size,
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
        SizedBox(width: compact ? 86 : 120, child: cell('大小', size)),
        SizedBox(width: (width * .38).clamp(208.0, 340.0), child: cell('状态', status)),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          selection,
          Expanded(
            child: inspect == null ? data : CupertinoButton(padding: EdgeInsets.zero, onPressed: inspect, child: data),
          ),
          SizedBox(width: 78, child: actions ?? cell('操作', null)),
        ],
      ),
    );
  }

  Widget _transferProgress(AppColors c, double? progress, String? speed, String? eta) {
    final style = c.itemMetadataStyle.copyWith(fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()]);
    final percent = progress == null ? FormatUtil.unknownText : FormatUtil.taskProgress(progress);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        Row(
          spacing: 6,
          children: [
            SizedBox(
              width: 48,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(percent, style: style.copyWith(color: c.label)),
              ),
            ),
            Expanded(
              child: CupertinoLinearActivityIndicator(
                height: 4,
                progress: progress ?? 0,
                color: speed == null ? c.disabled : c.action,
              ),
            ),
          ],
        ),
        if (speed != null && eta != null)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Icon(CupertinoIcons.arrow_down, size: 12, color: c.secondary),
                Text(speed, style: style),
                const SizedBox(width: 4),
                Icon(CupertinoIcons.clock, size: 12, color: c.secondary),
                Text('预计 ${eta.replaceFirst(RegExp(r'^约'), '')}', style: style),
              ],
            ),
          ),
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
    final showProgress = active || task.canResume || task.taskStatus == TaskStatus.queued;
    final statusLabel = switch (task.taskStatus) {
      TaskStatus.completed => '已完成',
      TaskStatus.paused => '已暂停',
      TaskStatus.queued => '队列中',
      TaskStatus.error => '下载失败',
      _ => task.taskStatus.description,
    };
    // 按各列实际展示的值刷新，避免下载进度变化时连带重绘操作按钮。
    Widget live<T>(T Function(DownloadTask) select, Widget Function(T) build) =>
        RepaintBoundary(child: Builder(builder: (context) => build(context.select(select))));

    // 行内按钮和右键菜单使用同一组操作，保留原来的网络检查和删除确认。
    final ({IconData icon, String label, VoidCallback run})? transfer;
    if (_canOperateTask(task, _TaskOperation.pause)) {
      transfer = (icon: CupertinoIcons.pause, label: '暂停下载', run: () => _pauseTasks({task}));
    } else if (_canOperateTask(task, _TaskOperation.resume)) {
      transfer = (icon: CupertinoIcons.cloud_download, label: '继续下载', run: () => _resumeTasks({task}));
    } else {
      transfer = null;
    }
    final open = done && !kIsWeb
        ? DesktopOpenAction(isDirectory: task.isDirectory, resolvePath: () => _taskPath(task))
        : null;
    const removeLabel = '删除任务';
    final VoidCallback? remove = _canDeleteTask(task) ? () => _deleteTasks({task}) : null;
    final highlighted = selected || task == _inspected;
    // 悬停只更新行底色，复用任务进度、操作按钮和监听器。
    final content = SizedBox(
      height: _rowHeight,
      child: _taskColumns(
        c,
        width,
        selection: _selectionCell(
          '选择 ${task.name}',
          selected,
          remove == null
              ? null
              : () => _updateDesktop(() {
                  if (selected) {
                    _selectedTasks.remove(task);
                  } else {
                    _selectedTasks.add(task);
                  }
                }),
        ),
        inspect: inspect,
        name: Row(
          spacing: 10,
          children: [
            if (width >= 580)
              FileIcon.build(task.isDirectory ? 'folder' : FileIcon.kindForExtension(task.extension), c, size: 28),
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
        size: live(
          (t) => (FormatUtil.size(t.totalSize), done ? null : FormatUtil.size(t.totalDone)),
          (sizes) => FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 3,
              children: [
                Text(sizes.$1, style: secondary.copyWith(color: c.label)),
                if (sizes.$2 != null) Text(sizes.$2!, style: secondary.copyWith(fontSize: 12)),
              ],
            ),
          ),
        ),
        status: Row(
          children: [
            SizedBox(
              width: 74,
              child: Row(
                spacing: 5,
                children: [
                  Icon(CupertinoIcons.circle_fill, size: 9, color: c.taskStatusColor(task.taskStatus)),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: live(
                        (task) => task.statusHint,
                        (hint) => Text(hint ?? statusLabel, style: secondary.copyWith(color: c.label)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (showProgress)
              Expanded(
                child: live(
                  (t) => (
                    FormatUtil.taskFraction(t.progress),
                    active ? FormatUtil.speed(t.downloadRate) : null,
                    active
                        ? FormatUtil.eta(remainingBytes: t.totalSize - t.totalDone, bytesPerSec: t.downloadRate)
                        : null,
                  ),
                  (data) => _transferProgress(c, data.$1, data.$2, data.$3),
                ),
              ),
          ],
        ),
        actions: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (open != null)
              open.button(context)
            else if (transfer != null)
              DesktopActionButton(
                icon: transfer.icon,
                label: transfer.label,
                hoverColor: c.action,
                onPressed: transfer.run,
              )
            else
              const SizedBox(width: DesktopActionButton.size),
            const SizedBox(width: 6),
            DesktopActionButton(
              icon: CupertinoIcons.trash,
              label: removeLabel,
              hoverColor: c.destructive,
              onPressed: remove,
            ),
          ],
        ),
      ),
    );
    final row = DesktopHoverRow(selected: highlighted, builder: (_) => content);
    if (task.taskStatus == TaskStatus.deleting) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: (details) {
        final link = task.downloadLink();
        Widget item(IconData icon, String title, VoidCallback run, {bool destructive = false}) =>
            GlassContextMenuAction(
              height: 34,
              icon: Icon(icon, size: 16, color: destructive ? c.destructive : null),
              isDestructive: destructive,
              onPressed: () {
                // 菜单打开期间任务可能已被移除，不能操作同名的新任务。
                final key = task.key;
                if (mounted && key != null && TaskManager.instance[key] == task) run();
              },
              child: Text(title, style: TextStyle(fontSize: 13, color: destructive ? c.destructive : null)),
            );
        showGlassContextMenu<void>(
          context: context,
          targetRect: details.globalPosition & const Size.square(1),
          menuWidth: 184,
          borderRadius: 10,
          enableHaptics: false,
          actions: [
            if (transfer != null) item(transfer.icon, transfer.label, transfer.run),
            if (open != null)
              item(DesktopOpenAction.icon, open.label, () => open.run(context))
            else
              item(CupertinoIcons.folder, '查看任务文件', openFiles),
            if (link != null) item(CupertinoIcons.link, '复制下载链接', () => _copyLink(link)),
            if (remove != null) item(CupertinoIcons.trash, removeLabel, remove, destructive: true),
          ],
        );
      },
      child: row,
    );
  }

  Future<String> _taskPath(DownloadTask task) async {
    final base = task.savePath;
    if (!p.isAbsolute(base)) return '';
    // 单文件种子可能带有额外子目录，优先打开引擎返回的实际文件。
    final key = task.key;
    if (!task.isDirectory && key != null && key.keyType == kKeyTypeBt) {
      final details = await DownloadEngineBinding.getTask(key);
      if (!mounted || TaskManager.instance[key] != task || !details.isSuccess) return '';
      final path = details.data?.files.firstOrNull?.fullPath;
      if (path != null && path.isNotEmpty) return p.isWithin(base, path) ? path : '';
    }
    final name = task.rootName;
    if (name.isEmpty || name == '.' || name == '..' || p.basename(name) != name || p.isAbsolute(name)) return '';
    return p.join(base, name);
  }

  Future<void> _copyLink(String link) async {
    try {
      await Clipboard.setData(ClipboardData(text: link));
      if (mounted) GlassToast.show(context, message: '已复制下载链接');
    } on PlatformException {
      if (mounted) desktopError(context, '复制失败');
    }
  }
}
