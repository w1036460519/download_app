import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../engine/download_engine_binding.dart';
import '../engine/engine_http.dart';
import '../engine/generated/engine.pb.dart' as pb;
import '../engine/kernel_tasks.dart';
import '../engine/remote_subscription.dart';
import 'local_video_player.dart';

const _rights = {
  'view': '查看任务和来源',
  'play': '播放媒体（含下载中）',
  'add': '添加任务和修改文件选择',
  'pause': '暂停',
  'resume': '继续',
  'delete': '删除任务和文件',
  'config': '调整限速和并发数',
};

class DeviceSettings extends StatefulWidget {
  const DeviceSettings({super.key});
  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push<void>(CupertinoPageRoute(builder: (_) => const DeviceSettings()));
  @override
  State<DeviceSettings> createState() => _DeviceState();
}

class _DeviceState extends State<DeviceSettings> {
  final input = TextEditingController();
  final allow = <String>{};
  late final StreamSubscription<pb.Event> events;
  EngineHttp get http => DownloadEngineBinding.gateway;
  JsonObject state = {};
  String notice = '';
  bool busy = false;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    events = http.notifications.listen((e) {
      if (e.kind != pb.Event_Kind.CHANGED) unawaited(refresh());
    });
    unawaited(refresh());
  }

  @override
  void dispose() {
    events.cancel();
    input.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final n = ++revision;
    try {
      final info = await http.read('devices', null, (v) => v as JsonObject);
      if (mounted && n == revision) setState(() => state = info);
    } catch (_) {
      if (mounted && n == revision) setState(() => notice = '设备信息暂时不可用');
    }
  }

  Future<void> run(String action, JsonObject body) async {
    if (busy) return;
    setState(() {
      busy = true;
      notice = '';
    });
    try {
      await http.read<void>('devices/$action', body, (_) {});
      if (!mounted) return;
      if (action == 'pair') {
        input.clear();
        allow.clear();
        notice = '已授权，请在对方设备完成配对。';
      }
      await refresh();
    } catch (_) {
      if (mounted) notice = '操作失败，请检查配对信息或撤销已有授权后重试。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pair() async {
    try {
      final data = jsonDecode(input.text.trim()) as JsonObject;
      final id = data['client_id'] as String;
      if (data['addr'] == null || id == state['client_id']) throw const FormatException();
      final confirmed = await showCupertinoDialog<bool>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: const Text('授权此设备？'),
          content: Text('$id\n请通过可信渠道核对配对信息。\n允许对方执行的操作\n${allow.map((k) => _rights[k]).join("、")}'),
          actions: [
            CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认授权')),
          ],
        ),
      );
      if (mounted && confirmed == true) {
        await run('pair', {'client_id': id, 'addr': data['addr'], 'allow': allow.toList()});
      }
    } catch (_) {
      if (mounted) setState(() => notice = '请粘贴对方完整的配对信息。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = state['addr'] != null;
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: const Text('设备互联'),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: refresh,
          child: const Icon(CupertinoIcons.refresh),
        ),
      ),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text('两台设备分别启用互联，交换配对信息，再分别选择允许对方使用的功能。配对和权限会保存在本机。关闭互联可暂停连接，撤销授权会移除这台设备。'),
                if (state['enabled'] == true)
                  CupertinoButton(onPressed: busy ? null : () => run('stop', {}), child: const Text('关闭设备互联')),
                if (state['enabled'] == true && !enabled) const Text('互联已暂停，网络可用后将自动恢复。'),
                for (final peer in (state['devices'] as List? ?? const []).cast<JsonObject>())
                  CupertinoListTile(
                    title: Text(peer['client_id']),
                    subtitle: Text(peer['online'] ? '在线 · 远程操作' : '等待对方连接'),
                    onTap: peer['online']
                        ? () =>
                              Navigator.of(context)
                                  .push(CupertinoPageRoute<void>(builder: (_) => _RemoteTasks(peer['client_id'])))
                        : null,
                    trailing: CupertinoButton(
                      onPressed: busy ? null : () => run('revoke', {'client_id': peer['client_id']}),
                      child: const Text('撤销'),
                    ),
                  ),
                if (state['enabled'] != true || !enabled)
                  CupertinoButton(
                    onPressed: busy ? null : () => run('start', {}),
                    child: Text(state['enabled'] == true ? '重新连接' : '启用设备互联'),
                  ),
                if (enabled) ...[
                  CupertinoButton(
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: jsonEncode({'client_id': state['client_id'], 'addr': state['addr']})),
                      );
                      if (mounted) setState(() => notice = '已复制本机配对信息');
                    },
                    child: const Text('复制本机配对信息'),
                  ),
                  const SizedBox(height: 16),
                  CupertinoTextField(controller: input, placeholder: '粘贴对方配对信息', minLines: 2, maxLines: 4),
                  for (final r in _rights.entries)
                    CupertinoListTile(
                      title: Text(r.value),
                      trailing: CupertinoSwitch(
                        value: allow.contains(r.key),
                        onChanged: (yes) => setState(() {
                          if (yes) {
                            allow.add(r.key);
                          } else {
                            allow.remove(r.key);
                          }
                        }),
                      ),
                    ),
                  CupertinoButton.filled(onPressed: busy || allow.isEmpty ? null : pair, child: const Text('配对并授权')),
                ],
                if (notice.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 16), child: Text(notice)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RemoteTasks extends StatefulWidget {
  const _RemoteTasks(this.id);
  final String id;
  @override
  State<_RemoteTasks> createState() => _RemoteState();
}

class _RemoteState extends State<_RemoteTasks> {
  late final KernelTasks tasks;
  late final RemoteSubscription subscription;
  final link = TextEditingController();
  List<TaskSnapshot> items = [];
  Set<String> rights = const {};
  String notice = '';
  @override
  void initState() {
    super.initState();
    final gateway = DownloadEngineBinding.gateway;
    tasks = KernelTasks(gateway.target(widget.id), widget.id);
    subscription = RemoteSubscription(
      events: gateway.notifications,
      localId: gateway.clientId,
      remoteId: widget.id,
      loadPermissions: () => tasks.http.read('devices/permissions', null, (v) => (v as List).cast<String>().toSet()),
      onPermissions: (value) => setState(() => rights = value),
      read: (full) async => (await tasks.synchronize(reconnect: full)).items,
      publish: (rows) => setState(() {
        items = rows;
        notice = '';
      }),
      report: (message) => setState(() => notice = message),
    );
  }

  @override
  void dispose() {
    subscription.dispose();
    link.dispose();
    super.dispose();
  }

  Future<void> action(String verb, [TaskSnapshot? task]) async {
    try {
      if (verb == 'Remove') {
        final yes = await showCupertinoDialog<bool>(
          context: context,
          builder: (ctx) => CupertinoAlertDialog(
            title: const Text('移除远端任务？'),
            content: Text(task!.name),
            actions: [
              CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
              CupertinoDialogAction(
                isDestructiveAction: true,
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('移除并保留文件'),
              ),
            ],
          ),
        );
        if (yes != true || !mounted) return;
      }
      final result = task == null
          ? await tasks.http.call<void>('tasks/add', {'link': link.text.trim()}, (_) {})
          : await tasks.control(verb, task.key);
      if (!mounted) return;
      if (result.isSuccess && task == null) link.clear();
      setState(() => notice = result.isSuccess ? '操作成功' : '操作未完成，请检查权限和任务状态。');
    } catch (_) {
      if (mounted) setState(() => notice = '操作失败，未自动重试');
    }
  }

  Future<void> play(TaskSnapshot task) async {
    try {
      final result = await tasks.detail(task.key);
      final files = result.data?.files.where(LocalVideoPlayer.supportsFile).toList() ?? [];
      if (!mounted) return;
      if (files.isEmpty) {
        setState(() => notice = '没有可播放的 MP4 或 MP3 文件');
        return;
      }
      var chosen = files.first;
      if (files.length > 1) {
        final selection = await showCupertinoModalPopup<TaskFile>(
          context: context,
          builder: (ctx) => CupertinoActionSheet(
            title: const Text('选择播放文件'),
            actions: [
              for (final file in files)
                CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, file), child: Text(file.path)),
            ],
            cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          ),
        );
        if (!mounted || selection == null || !rights.contains('play')) return;
        chosen = selection;
      }
      final error = await LocalVideoPlayer.open(context, chosen, playlist: files, taskKeyFor: (_) => task.key);
      if (mounted && error != null) setState(() => notice = error);
    } catch (_) {
      if (mounted) setState(() => notice = '无法打开远端媒体');
    }
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    navigationBar: CupertinoNavigationBar(
      middle: const Text('远程任务'),
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: subscription.refresh,
        child: const Icon(CupertinoIcons.refresh),
      ),
    ),
    child: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (rights.contains('add'))
            CupertinoTextField(
              controller: link,
              placeholder: '添加下载链接到远端 Downloads 目录',
              suffix: CupertinoButton(onPressed: () => action('Add'), child: const Text('添加')),
            ),
          if (notice.isNotEmpty) Text(notice),
          if (rights.contains('view'))
            for (final task in items)
              CupertinoListTile(
                title: Text(task.name),
                subtitle: Text('${task.status.description} · ${task.totalDone} / ${task.totalSize} B'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (LocalVideoPlayer.available &&
                        rights.contains('play') &&
                        (task.key.keyType == kKeyTypeBt ||
                            task.name.toLowerCase().endsWith('.mp4') ||
                            task.name.toLowerCase().endsWith('.mp3')))
                      CupertinoButton(onPressed: () => play(task), child: const Icon(CupertinoIcons.play_circle)),
                    if ((task.totalSize <= 0 || task.totalDone < task.totalSize) &&
                        rights.contains(task.status.canResume ? 'resume' : 'pause'))
                      CupertinoButton(
                        onPressed: () => action(task.status.canResume ? 'Resume' : 'Pause', task),
                        child: Icon(task.status.canResume ? CupertinoIcons.play : CupertinoIcons.pause),
                      ),
                    if (rights.contains('delete'))
                      CupertinoButton(onPressed: () => action('Remove', task), child: const Icon(CupertinoIcons.trash)),
                  ],
                ),
              ),
        ],
      ),
    ),
  );
}
