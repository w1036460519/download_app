import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../engine/download_engine_binding.dart';
import '../task_status.dart';
import '../torrent_file_page.dart';
import '../utils/app_colors.dart';
import '../utils/format_util.dart';

/// 移动详情和桌面抽屉共享操作入口。只有用户打开对应面板时才读取完整清单或站点统计。
class BtTaskControls extends StatelessWidget {
  const BtTaskControls({super.key, required this.detail, this.desktop = false});

  final TaskSnapshot detail;
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    final key = detail.key;
    final live =
        detail.status != TaskStatus.completed ||
        const {'Waiting', 'Available', 'Serving', 'Stopping'}.contains(detail.share);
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
              action('Peer', (_) => BtPeerDialog(task: key, live: live)),
              action('Tracker', (_) => BtTrackerDialog(task: key, live: live, announce: detail.announceAfterComplete)),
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
            height: 616,
            decoration: BoxDecoration(color: c.elevatedSurface, borderRadius: BorderRadius.circular(18)),
            child: Column(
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
                Expanded(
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
    this.live = true,
    this.load = DownloadEngineBinding.btTrackers,
    this.save = DownloadEngineBinding.updateBtTrackers,
  });

  final TaskKey task;
  final bool? announce;
  final bool live;
  final Future<DwResult<List<BtTracker>>> Function(TaskKey) load;
  final Future<DwResult<TrackerUpdate>> Function(TaskKey, List<String>, bool?) save;

  @override
  State<BtTrackerDialog> createState() => _BtTrackerDialogState();
}

class _BtTrackerDialogState extends State<BtTrackerDialog> {
  final _input = TextEditingController();
  final _expanded = <(int, String)>{};
  Timer? _refresh;
  late Future<DwResult<List<BtTracker>>> _snapshot = _load();

  // 仅在弹窗打开时查询本地统计。前一次读取结束后再计时，避免慢请求堆积。
  Future<DwResult<List<BtTracker>>> _load() async {
    final result = await widget.load(widget.task);
    if (mounted && widget.live) {
      final pending = result.data?.any((row) => row.inFlight || row.state == 'unchecked') ?? false;
      _refresh = Timer(Duration(seconds: pending ? 3 : 10), () {
        setState(() {
          _snapshot = _load();
        });
      });
    }
    return result;
  }

  late bool? _saved = widget.announce;
  late bool? _announce = _saved;
  bool _busy = false;
  bool _hasUrls = false;
  String? _message;
  bool _failed = false;

  @override
  void dispose() {
    _refresh?.cancel();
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
        if (!widget.live) _snapshot = _load();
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
      title: '任务 Tracker',
      busy: _busy,
      child: FutureBuilder<DwResult<List<BtTracker>>>(
        future: _snapshot,
        builder: (context, snapshot) {
          final rows = snapshot.data?.data;
          return CustomScrollView(
            primary: false,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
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
                              if (v != null) setState(() => _announce = v);
                            },
                          ),
                        ],
                      ),
                      Text('关闭后不影响 Peer 分享、DHT 和 PEX。', style: c.itemMetadataStyle),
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
                          child: Text(
                            message,
                            style: c.itemMetadataStyle.copyWith(color: _failed ? c.error : c.success),
                          ),
                        ),
                      CupertinoButton.filled(
                        onPressed: changed && !_busy ? _save : null,
                        child: Text(_busy ? '保存中…' : '保存更改'),
                      ),
                      Text(widget.live ? '站点统计 · 自动刷新' : '站点统计', style: c.itemNameStyle),
                      if (rows != null && rows.isNotEmpty)
                        Text(
                          '已有结果 ${rows.where((r) => !r.inFlight && r.state != 'unchecked').length}/${rows.length} · '
                          '请求中 ${rows.where((r) => r.inFlight).length} · '
                          '待通告 ${rows.where((r) => !r.inFlight && r.state == 'unchecked').length}',
                          style: c.itemMetadataStyle,
                        ),
                      if (rows == null)
                        if (snapshot.data case final result?)
                          Text(result.message, style: c.itemMetadataStyle.copyWith(color: c.error))
                        else
                          const CupertinoActivityIndicator()
                      else if (rows.isEmpty)
                        Text('暂无站点统计', style: c.itemMetadataStyle),
                    ],
                  ),
                ),
              ),
              if (rows != null)
                SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, index) {
                    final row = rows[index];
                    final id = (row.index, row.version);
                    return _TrackerRow(
                      row,
                      key: ValueKey(id),
                      expanded: _expanded.contains(id),
                      onToggle: () => setState(() {
                        if (!_expanded.remove(id)) _expanded.add(id);
                      }),
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}

class _TrackerRow extends StatelessWidget {
  const _TrackerRow(this.row, {super.key, required this.expanded, required this.onToggle});
  final bool expanded;
  final VoidCallback onToggle;

  final BtTracker row;

  @override
  Widget build(BuildContext context) {
    final state = row.inFlight
        ? '请求中'
        : switch (row.state) {
            'available' => '可用',
            'empty' => '无节点',
            'filtered' => '节点已过滤',
            'blocked' => '策略拒绝',
            'rejected' => '站点拒绝',
            'timeout' => '超时',
            'unreachable' => '无法连接',
            'invalid_response' => '响应无效',
            'unchecked' => row.requests == 0 ? '待首次通告' : '待重新通告',
            _ => '未知状态',
          };
    final tone = row.inFlight
        ? _NetworkTone.pending
        : switch (row.state) {
            'available' => _NetworkTone.success,
            'empty' || 'filtered' => _NetworkTone.warning,
            'blocked' || 'timeout' || 'unreachable' || 'rejected' || 'invalid_response' => _NetworkTone.error,
            _ => _NetworkTone.neutral,
          };
    final endpoint = row.endpoint;
    final stats = expanded
        ? <String>[
            '通告 ${row.requests} 次',
            '成功 ${row.successes} 次',
            '失败 ${row.failures} 次',
            '超时 ${row.timeouts} 次',
            '连续失败 ${row.consecutiveFailures} 次',
            '耗时 ${row.elapsedMs == null ? '—' : '${row.elapsedMs} ms'}',
            '上次接纳 ${row.peers}',
            '累计接纳 ${row.acceptedPeers} / ${row.receivedPeers}',
            if (row.seeders != null || row.leechers != null) ...[
              '做种 ${row.seeders ?? '—'}',
              '下载中 ${row.leechers ?? '—'}',
            ],
            '接收 ${FormatUtil.size(row.received)}',
            '发送 ${FormatUtil.size(row.sent)}',
            if (row.intervalSeconds case final n?) '建议间隔 $n 秒',
            if (row.minIntervalSeconds case final n?) '最短间隔 $n 秒',
            if (row.retryIntervalSeconds case final n?) '失败重试 $n 秒',
          ]
        : const <String>[];
    return _NetworkRow(
      expanded: expanded,
      onToggle: onToggle,
      summary: '${row.peers} Peer',
      endpoint: endpoint ?? 'Tracker #${row.index}',
      subtitle: endpoint == null ? row.version : '#${row.index} · ${row.version}',
      state: state,
      tone: tone,
      stats: stats,
      times: expanded
          ? [
              if (_localTime(row.lastAnnounceAtMs) case final last?) '上次通告 $last',
              if (_localTime(row.nextAtMs) case final next?) '下次通告 $next',
            ]
          : const [],
    );
  }
}

class BtPeerDialog extends StatefulWidget {
  const BtPeerDialog({super.key, required this.task, this.live = true, this.load = DownloadEngineBinding.btPeers});

  final TaskKey task;
  final bool live;
  final Future<DwResult<List<BtPeer>>> Function(TaskKey) load;

  @override
  State<BtPeerDialog> createState() => _BtPeerDialogState();
}

class _BtPeerDialogState extends State<BtPeerDialog> {
  // 刷新会按连接状态重排节点，展开状态跟随地址与协议版本。
  final _expanded = <(String, String)>{};
  Timer? _timer;
  List<BtPeer>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final result = await widget.load(widget.task);
    if (!mounted) return;
    setState(() {
      _rows = result.data;
      _error = result.isSuccess ? null : '暂时无法读取 Peer，请确认本机引擎已更新';
    });
    if (widget.live) _timer = Timer(const Duration(seconds: 3), _refresh);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final rows = _rows;
    return _Panel(
      title: '任务 Peer',
      busy: false,
      child: rows == null || rows.isEmpty
          ? Center(
              child: rows == null && _error == null
                  ? const CupertinoActivityIndicator()
                  : Text(_error ?? '暂无 Peer 记录', style: c.itemMetadataStyle),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text(
                    '已连接 ${rows.where((r) => r.state == 'connected').length} · '
                    '连接中 ${rows.where((r) => r.state == 'connecting').length} · '
                    '共 ${rows.length} 条记录',
                    style: c.itemMetadataStyle,
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    primary: false,
                    itemCount: rows.length,
                    itemBuilder: (_, index) {
                      final row = rows[index];
                      final id = (row.endpoint, row.version);
                      return _PeerRow(
                        row,
                        key: ValueKey(id),
                        expanded: _expanded.contains(id),
                        onToggle: () => setState(() {
                          if (!_expanded.remove(id)) _expanded.add(id);
                        }),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

class _PeerRow extends StatelessWidget {
  const _PeerRow(this.row, {super.key, required this.expanded, required this.onToggle});
  final bool expanded;
  final VoidCallback onToggle;
  final BtPeer row;

  @override
  Widget build(BuildContext context) {
    final (state, tone) = switch (row.state) {
      'connected' => ('已连接', _NetworkTone.success),
      'connecting' => ('连接中', _NetworkTone.pending),
      'backoff' => ('等待重试', _NetworkTone.error),
      'idle' => ('未连接', _NetworkTone.neutral),
      'discovered' => ('已发现', _NetworkTone.neutral),
      _ => ('未知状态', _NetworkTone.neutral),
    };
    return _NetworkRow(
      expanded: expanded,
      onToggle: onToggle,
      summary: '交付 ${row.successes} 次',
      endpoint: row.endpoint,
      subtitle: [row.version, if (row.sources.isNotEmpty) row.sources].join(' · '),
      state: state,
      tone: tone,
      stats: expanded
          ? [
              '有效交付 ${row.successes} 次',
              '累计失败 ${row.failures} 次',
              '连续传输失败 ${row.transportFailures}',
              '连续校验失败 ${row.validationFailures}',
            ]
          : const [],
      times: expanded
          ? [
              if (_localTime(row.lastAttempt) case final last?) '上次尝试 $last',
              if (_localTime(row.retryAt) case final retry?) '冷却结束 $retry',
            ]
          : const [],
    );
  }
}

String? _localTime(int? milliseconds) {
  if (milliseconds == null || milliseconds <= 0 || milliseconds > 8640000000000000) return null;
  return DateTime.fromMillisecondsSinceEpoch(milliseconds).toString().split('.').first;
}

// 圆点跟随系统外观和增强对比度，展开后的文字使用应用的小字号配色。
enum _NetworkTone {
  success(CupertinoColors.systemGreen),
  error(CupertinoColors.systemRed),
  warning(CupertinoColors.systemOrange),
  pending(CupertinoColors.systemBlue),
  neutral(CupertinoColors.systemGrey);

  const _NetworkTone(this.dot);
  final CupertinoDynamicColor dot;

  Color text(AppColors colors) => switch (this) {
    success => colors.success,
    error => colors.error,
    warning => colors.warning,
    pending => AppColors.primary,
    neutral => colors.secondary,
  };
}

class _NetworkRow extends StatelessWidget {
  const _NetworkRow({
    required this.endpoint,
    required this.summary,
    required this.expanded,
    required this.onToggle,
    required this.subtitle,
    required this.state,
    required this.tone,
    required this.stats,
    required this.times,
  });

  final String endpoint, summary, subtitle, state;
  final bool expanded;
  final VoidCallback onToggle;
  final _NetworkTone tone;
  final List<String> stats, times;

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    const duration = Duration(milliseconds: 180);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.separator, width: .5)),
      ),
      child: DefaultTextStyle(
        style: c.itemMetadataStyle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              expanded: expanded,
              value: state,
              child: CupertinoButton(
                padding: const EdgeInsets.symmetric(vertical: 10),
                onPressed: onToggle,
                child: Row(
                  spacing: 8,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: CupertinoDynamicColor.resolve(tone.dot, context),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        endpoint,
                        style: c.itemNameStyle,
                        maxLines: expanded ? null : 2,
                        overflow: expanded ? null : TextOverflow.ellipsis,
                      ),
                    ),
                    Text(summary, style: c.itemMetadataStyle),
                    AnimatedRotation(
                      turns: expanded ? .25 : 0,
                      duration: duration,
                      child: Icon(CupertinoIcons.chevron_right, size: 14, color: c.secondary),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: duration,
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: !expanded
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(left: 16, bottom: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Row(
                            spacing: 10,
                            children: [
                              Expanded(child: Text(subtitle)),
                              Flexible(
                                child: Text(
                                  state,
                                  style: c.itemMetadataStyle.copyWith(
                                    color: CupertinoDynamicColor.resolve(tone.text(c), context),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          for (var i = 0; i < stats.length; i += 2)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 12,
                              children: [
                                Expanded(child: Text(stats[i])),
                                Expanded(child: i + 1 < stats.length ? Text(stats[i + 1]) : const SizedBox.shrink()),
                              ],
                            ),
                          for (final line in times) Text(line),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
