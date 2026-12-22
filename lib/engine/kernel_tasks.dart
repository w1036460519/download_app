import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../task_status.dart';
import 'engine_http.dart';
import 'kernel_files.dart';
import 'models/bt_traffic.dart';
import 'models/dw_result.dart';
import 'models/task_file.dart';
import 'models/task_snapshot.dart';

typedef TaskDetails = ({TaskSnapshot snapshot, List<TaskFile> files});

/// 增量读取的详情只在本次通知期间提供给页面，避免同一事件触发两次 inspect。
typedef TaskBatch = ({bool unchanged, List<TaskSnapshot> items, DwResult<TaskDetails>? Function(TaskKey key) detail});
typedef TorrentPreview = ({String fileFingerprint, String name, List<TaskFile> files});

class _Speed {
  int? at;
  int downloadRate = 0, uploadRate = 0;
  int downloaded = 0, uploaded = 0, maxDown = 0, maxUp = 0;
  final down = <double>[], up = <double>[];

  void record(int time, TaskSnapshot task) {
    final bytes = task.totalDone, sent = task.uploadedBytes;
    final downloading = task.status == TaskStatus.downloading;
    if (!downloading) downloadRate = 0;
    if (!downloading && task.share != 'Serving') {
      // 停止或暂停可能紧随最后一批数据，不能等下一个采样窗口才显示为零。
      uploadRate = 0;
      at = null;
      return;
    }
    if (at != null) {
      final elapsed = time - at!;
      if (elapsed < 500) return;
      down.add(downloading ? math.max(0, bytes - downloaded) * 1000 / elapsed : 0);
      up.add(math.max(0, sent - uploaded) * 1000 / elapsed);
      if (down.length > 60) {
        down.removeAt(0);
        up.removeAt(0);
      }
      downloadRate = down.last.round();
      uploadRate = up.last.round();
      maxDown = math.max(maxDown, downloadRate);
      maxUp = math.max(maxUp, uploadRate);
    }
    at = time;
    downloaded = bytes;
    uploaded = sent;
  }
}

JsonObject _object(Object? value) => value as JsonObject;
List<JsonObject> _rows(Object? value) => (value as List).cast<JsonObject>();

/// Rust 管理任务生命周期。这里仅保留已提交的界面快照、同步游标和速率样本。
class KernelTasks {
  KernelTasks(this.http, this.clientId, {this.onTraffic});
  final void Function(BtTraffic)? onTraffic;
  final EngineHttp http;
  final String clientId;
  final _speed = <KernelId, _Speed>{};
  final _clock = Stopwatch()..start();
  final _visible = <KernelId, TaskSnapshot>{};
  List<TaskSnapshot>? _published;
  String? _cursor;
  int? _ratio;
  List<String> _trackers = const [];

  Future<DwResult<void>> setSharingStopped(TaskKey key, bool stopped) async {
    final id = key.kernelId;
    if (id == null || key.clientId != clientId || (key.keyType != kKeyTypeBt && key.keyType != kKeyTypeEd2k)) {
      return const DwResult(code: 3, message: '此任务不支持分享');
    }
    return http.command({
      'Sharing': [taskRef(id)['task_id'], !stopped],
    });
  }

  Future<void> _apply(KernelId id, JsonObject task, int ratio) async {
    if (task['protocol'] == 'Http' || task['deleting'] == true) return;
    final policy = task['policy'];
    if (ratio == 0 ? policy != 'Unlimited' : policy is! Map || policy['Ratio'] != ratio) {
      await _command({
        'Policy': [
          taskRef(id)['task_id'],
          ratio == 0 ? 'Unlimited' : {'Ratio': ratio},
        ],
      });
    }
  }

  Future<void> configure({
    required int shareRatio,
    required bool enabled,
    required List<String> trackerUrls,
    required int slots,
  }) async {
    final session = await http.read('v1/session', null, _object);
    if (session['slots']['downloads'] != slots) {
      await _command({
        'SetSlots': {'downloads': slots, 'uploads': session['slots']['uploads']},
      });
    }
    // 先禁止、后更新倍率、最后才放行，避免策略切换时短暂超额上传。
    // 全局开关不写任何任务的 manual_stop。只有用户操作单个任务才会发 Sharing。
    final wasEnabled = session['sharing_enabled'] as bool;
    if (!enabled && wasEnabled) await _command({'GlobalSharing': false});
    if (_ratio != shareRatio) {
      // 初次配置与倍率变更共用一次列表，后续事件从这次读取前的游标继续。
      await _refresh(policy: shareRatio);
      _ratio = shareRatio;
    }
    _trackers = List.unmodifiable(trackerUrls);
    if (enabled && !wasEnabled) await _command({'GlobalSharing': true});
  }

  Future<void> _command(JsonObject command) async {
    final r = await http.command(command);
    if (!r.isSuccess) throw EngineRequestError(r.code, r.message);
  }

  Future<DwResult<void>> addLink(String link, String directory) async {
    final root = await downloadDirectory(directory);
    return _add({'link': link, 'directory': root, 'share_ratio': _ratio ?? 0, 'trackers': _trackers});
  }

  /// 单次提交。回执丢失时由后续变更同步展示内核已经接受的任务。
  Future<DwResult<void>> _add(JsonObject body) => http.call<void>('v1/tasks/add', body, (data) {
    kernelId((data as JsonObject)['task_id']);
  });

  Future<TorrentPreview> preview(String path) async {
    final meta = await http.read('v1/bt/preview', {'torrent_path': File(path).absolute.path}, _object);
    final items = torrentFiles(meta);
    return (
      fileFingerprint: meta['fingerprint'] as String,
      name: torrentTitle(items, p.basenameWithoutExtension(path)),
      files: items,
    );
  }

  /// 已预览的种子由页面在确认时传回。取消或关闭页面后引擎客户端不保留原件和文件清单。
  Future<DwResult<void>> addTorrent(
    String path,
    TorrentPreview? confirmed,
    String directory,
    List<int>? indexes,
  ) async {
    final meta = confirmed ?? await preview(path);
    final origin = sha256.convert(utf8.encode(p.normalize(File(path).absolute.path))).toString();
    final ids = meta.files.map((f) => f.fileIndex).toList();
    final selected = indexes ?? ids;
    if (selected.isEmpty || selected.toSet().length != selected.length || !ids.toSet().containsAll(selected)) {
      throw const FormatException('所选种子文件无效');
    }
    final root = await downloadDirectory(directory);
    final request = sha256.convert(utf8.encode(jsonEncode([origin, meta.fileFingerprint, root]))).toString();
    return _add({
      'source': {
        'kind': 'imported_torrent',
        'request': request,
        'fingerprint': meta.fileFingerprint,
        'directory': root,
        'name': meta.name,
        'selected': selected,
      },
      'share_ratio': _ratio ?? 0,
    });
  }

  Future<DwResult<void>> control(String action, TaskKey key) async {
    final id = key.kernelId;
    if (id == null || key.clientId != clientId) return const DwResult(code: 3, message: '任务标识无效');
    final wireId = taskRef(id)['task_id'];
    return http.command({
      action: action == 'Remove' || action == 'Purge' ? wireId : {'Task': wireId},
    });
  }

  Future<JsonObject?> _inspect(KernelId id) => http.read('v1/tasks/inspect', taskRef(id), (value) {
    if (value == null) return null;
    final row = _object(value);
    if (kernelId(row['task_id']) != id) throw const FormatException('任务详情实例不匹配');
    return row;
  });

  /// 先取游标再读快照。两次请求间发生的修改最多多读一次，不会漏掉删除。
  /// 所有变更都成功解析后才替换界面数据和游标。网络中断时下一轮从原位置继续。
  Future<Map<KernelId, JsonObject?>?> _refresh({int? policy, bool reconnect = false}) async {
    final cursor = reconnect ? null : _cursor;
    final change = await http.read('v1/tasks/changes', {'cursor': ?cursor}, _object);
    final traffic = parseBtTraffic(change['bt_traffic']);
    final next = change['cursor'] as String;
    if (next.isEmpty) throw const FormatException('任务游标为空');
    final reset = change['reset'] as bool;
    final ids = (change['task_ids'] as List).map(kernelId).toSet();
    final full = cursor == null || reset || policy != null;
    final rows = <KernelId, JsonObject?>{};
    if (full) {
      for (final row in await http.read('v1/tasks/list', {}, _rows)) {
        final id = kernelId(row['task_id']);
        if (rows.containsKey(id)) throw const FormatException('任务列表实例重复');
        rows[id] = row;
      }
    } else {
      for (final id in ids) {
        rows[id] = await _inspect(id);
      }
    }
    final updates = <KernelId, TaskSnapshot>{};
    for (final MapEntry(key: id, value: row) in rows.entries) {
      if (row == null) continue;
      final view = row['view'] as JsonObject;
      if (policy != null && view['recovery_blocked'] != true) {
        await _apply(id, view['task'] as JsonObject, policy);
      }
      updates[id] = _snapshot(row);
    }
    if (full) {
      _visible.clear();
    } else {
      for (final id in rows.keys) {
        if (!updates.containsKey(id)) _visible.remove(id);
      }
    }
    _visible.addAll(updates);
    if (full || rows.isNotEmpty) _published = null;
    if (full || rows.length != updates.length) _speed.removeWhere((id, _) => !_visible.containsKey(id));
    _cursor = next;
    if (traffic != null) onTraffic?.call(traffic);
    return full ? null : rows;
  }

  /// 速率样本过期只改变本地展示。保留计数和采样时间作为下一段的基线。
  TaskSnapshot? expireRates(TaskSnapshot last) {
    final id = last.key.kernelId;
    final speed = _speed[id];
    if (id == null || speed == null || !identical(_visible[id], last)) return null;
    speed.downloadRate = speed.uploadRate = 0;
    for (final series in [speed.down, speed.up]) {
      series.add(0);
      if (series.length > 60) series.removeAt(0);
    }
    _published = null;
    return _visible[id] = last.withRates(0, 0, speed.maxDown, speed.maxUp);
  }

  Future<List<TaskSnapshot>> list() async => (await synchronize()).items;

  Future<TaskBatch> synchronize({bool reconnect = false}) async {
    final changed = await _refresh(reconnect: reconnect);
    // 只在实际收到数据时采样，空闲时不向内核请求速率。
    final now = _clock.elapsedMilliseconds;
    final unchanged = _published != null;
    if (!unchanged) {
      _visible.updateAll((id, task) {
        // 其他任务的通知不触发本实例的速率采样或详情刷新。
        if (changed != null && !changed.containsKey(id) && _speed.containsKey(id)) return task;
        final speed = _speed.putIfAbsent(id, _Speed.new);
        speed.record(now, task);
        final down = speed.downloadRate, up = speed.uploadRate;
        return down == task.downloadRate && up == task.uploadRate
            ? task
            : task.withRates(down, up, speed.maxDown, speed.maxUp);
      });
    }
    return (
      unchanged: unchanged,
      items: _published ??= List.unmodifiable(_visible.values),
      detail: (key) {
        final row = changed?[key.kernelId];
        if (row == null || _visible[key.kernelId]?.key != key) return null;
        return _decodeDetail(row);
      },
    );
  }

  TaskSnapshot _snapshot(JsonObject row, {bool detail = false}) {
    final id = kernelId(row['task_id']);
    final view = row['view'] as JsonObject;
    final task = view['task'] as JsonObject;
    final record = row['display'] as JsonObject;
    final kind = switch (task['protocol']) {
      'Http' => kKeyTypeHttp,
      'Bt' => kKeyTypeBt,
      'Ed2k' => kKeyTypeEd2k,
      _ => throw const FormatException('未知任务协议'),
    };
    final link = record['link'] as String? ?? '';
    final key = TaskKey(
      clientId: clientId,
      keyType: kind,
      kernelId: id,
      naturalKey: record['key'] as String? ?? (link.isEmpty ? '${id.$1}-${id.$2}' : link),
    );
    final state = row['state'];
    final paused = task['paused'] == true || view['global_paused'] == true || view['protocol_paused'] == true;
    final share = task['share'] as String?;
    final blocked = view['recovery_blocked'] == true;
    final failureKind = switch (state) {
      _ when blocked => 'recovery_blocked',
      'Failed' when task['download'] == 'Completed' && kind != kKeyTypeHttp => 'sharing',
      'Failed' => row['failure_kind'] as String? ?? 'kernel',
      _ => null,
    };
    final failed = switch (failureKind) {
      'recovery_blocked' => TaskSnapshot.storageBlockedMessage,
      'sharing' => '文件已下载完成，分享失败，请检查来源和网络后重试',
      null => null,
      _ => '下载失败',
    };
    final status = switch (task['download']) {
      _ when task['deleting'] == true => TaskStatus.deleting,
      _ when failed != null => TaskStatus.error,
      'Completed' => TaskStatus.completed,
      _ when paused => TaskStatus.paused,
      _ when state == 'Resolving' || state == 'AwaitingLayout' => TaskStatus.resolving,
      'Paused' || 'Stopping' => TaskStatus.paused,
      _ when state == 'Waiting' || state == 'Blocked' || state == 'Offline' => TaskStatus.queued,
      'Active' => TaskStatus.downloading,
      _ => TaskStatus.queued,
    };
    final now = DateTime.now().millisecondsSinceEpoch;
    final done = task['written'] as int;
    final total = task['selected_size'] as int? ?? ((task['size'] as int) > 0 ? task['size'] as int : -1);
    // 详情查询与尚未提交的增量都不改变事件采样的基线。
    final speed = _speed[id];
    final name = record['name'] as String;
    final root = record['path'] as String;
    return TaskSnapshot(
      key: key,
      name: name,
      savePath: root,
      extension: p.extension(name).replaceFirst('.', ''),
      isDirectory: record['directory'] == true,
      magnetLink: kind == kKeyTypeBt ? link : '',
      status: status,
      statusHint: switch ((status, state)) {
        (TaskStatus.queued, 'Offline') => '等待联网',
        (TaskStatus.queued, 'Blocked') => '等待资源',
        (TaskStatus.queued, 'Waiting') => '等待重试',
        (TaskStatus.resolving, 'AwaitingLayout') => '准备文件',
        _ => null,
      },
      httpStatus: row['http_status'] as int?,
      totalDone: done,
      verifiedBytes: task['verified'] as int?,
      recoverableBytes: task['recoverable'] as int?,
      sessionDownload: detail ? (row['session_body']?['download'] as num?)?.toInt() : null,
      sessionUpload: detail ? (row['session_body']?['upload'] as num?)?.toInt() : null,
      totalSize: total,
      downloadRate: status == TaskStatus.downloading ? (speed?.downloadRate ?? 0) : 0,
      uploadRate: status == TaskStatus.downloading || (!paused && share == 'Serving') ? (speed?.uploadRate ?? 0) : 0,
      uploadedBytes: (task['uploaded'] as num).toInt(),
      priority: view['priority'] as int? ?? 0,
      connections: detail ? (row['connections'] as List?)?.length : null,
      share: switch (share) {
        'Available' || 'Serving' || 'Waiting' when paused => 'Paused',
        _ => share,
      },
      sharingStoppedByUser: task['manual_stop'] == true,
      announceAfterComplete: detail ? row['announce_after_complete'] as bool? : null,
      trackerUpdate: detail ? TaskSnapshot.trackerUpdateLabel(record['tracker_update']) : null,
      failureKind: failureKind,
      downloadRateHistory: detail && speed != null ? List.unmodifiable(speed.down) : const [],
      uploadRateHistory: detail && speed != null ? List.unmodifiable(speed.up) : const [],
      maxDownloadRate: speed?.maxDown ?? 0,
      maxUploadRate: speed?.maxUp ?? 0,
      createdAtMs: record['created'] as int? ?? 0,
      modifiedAtMs: now,
      isDelete: false,
      lastError: failed ?? '',
    );
  }

  // 预分配的文件长度不能代表下载进度。只用内核确认的写入量。
  Future<List<TaskFile>> directory(String path) async {
    final owners = <String, FileOwner>{};
    final current = outputComparisonPath(await Directory(path).resolveSymbolicLinks());
    for (final snapshot in await list()) {
      final root = outputComparisonPath(snapshot.savePath);
      final top = p.join(root, snapshot.name);
      if (snapshot.key.keyType != kKeyTypeBt) {
        if (p.equals(current, root)) {
          owners[top] = (key: snapshot.key, index: -1, size: snapshot.totalSize, done: snapshot.totalDone);
        }
        continue;
      }
      // 只有打开种子实际所在的文件夹才请求文件明细。未解析磁链没有对应输出。
      if (snapshot.status == TaskStatus.resolving) continue;
      if (snapshot.isDirectory ? !p.equals(current, top) && !p.isWithin(top, current) : !p.equals(current, root)) {
        continue;
      }
      final row = await _inspect(snapshot.key.kernelId!);
      if (row == null) continue;
      for (final file in _details(row).files) {
        final output = outputComparisonPath(file.fullPath);
        if (p.equals(current, p.dirname(output))) {
          owners[output] = (key: snapshot.key, index: file.fileIndex, size: file.totalSize, done: file.totalDone);
        }
      }
    }
    return readDirectory(path, owners);
  }

  Future<DwResult<TaskDetails>> detail(TaskKey key) async {
    final id = key.kernelId;
    if (id == null || key.clientId != clientId) return const DwResult(code: 3, message: '任务标识无效');
    try {
      final row = await _inspect(id);
      if (row == null) return const DwResult(code: 3, message: '任务已移除');
      return _decodeDetail(row);
    } on EngineRequestError catch (error) {
      return DwResult(code: error.code, message: error.message);
    }
  }

  DwResult<TaskDetails> _decodeDetail(JsonObject row) {
    try {
      return DwResult(code: 0, data: _details(row));
    } on FormatException {
      return const DwResult(code: 1, message: '任务详情数据无效');
    } on TypeError {
      return const DwResult(code: 1, message: '任务详情字段类型不匹配');
    }
  }

  TaskDetails _details(JsonObject row) {
    final record = row['display'] as JsonObject;
    final snapshot = _snapshot(row, detail: true);
    final paths = (record['outputs'] as List?)?.cast<String?>() ?? const [];
    final sizes = (record['lengths'] as List?)?.cast<int>() ?? const [];
    final ids = (record['file_ids'] as List?)?.cast<int>() ?? const [];
    final verified = (record['verified_bytes'] as List?)?.cast<int?>();
    if ((verified != null && verified.length != paths.length) ||
        paths.length != sizes.length ||
        paths.length != ids.length ||
        ids.toSet().length != ids.length) {
      throw const FormatException('任务文件映射不完整');
    }
    final files = <TaskFile>[];
    for (final (index, path) in paths.indexed) {
      final checked = verified?[index];
      if (checked != null && (path == null || checked < 0 || checked > sizes[index])) {
        throw const FormatException('文件校验进度无效');
      }
      if (path == null) continue;
      final done = row['view']['task']['download'] == 'Completed'
          ? sizes[index]
          : paths.length == 1
          ? snapshot.totalDone
          : checked;
      files.add(
        localFile(path, sizes[index], index: ids[index], done: done, relative: relativeOutput(snapshot.savePath, path)),
      );
    }
    if (snapshot.key.keyType != kKeyTypeBt && snapshot.savePath.isNotEmpty) {
      files.add(
        localFile(p.join(snapshot.savePath, snapshot.name), snapshot.totalSize, index: -1, done: snapshot.totalDone),
      );
    }
    return (snapshot: snapshot, files: files);
  }
}
