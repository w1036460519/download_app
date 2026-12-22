import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../task_status.dart';
import 'engine_http.dart';
import 'kernel_files.dart';
import 'kernel_sources.dart';
import 'models/dw_result.dart';
import 'models/task_file.dart';
import 'models/task_snapshot.dart';
import 'storage_diagnostics.dart';

typedef TaskDetails = ({TaskSnapshot snapshot, List<TaskFile> files, String torrentPath});
typedef TorrentPreview = ({String infoHash, String name, List<TaskFile> files});

const _storageBlocked = '无法复核下载文件，请检查存储设备和目录权限后重启应用';

class _Speed {
  int? at;
  int downloaded = 0, uploaded = 0, maxDown = 0, maxUp = 0;
  final down = <double>[], up = <double>[];

  void record(int time, int bytes, int sent) {
    if (at != null) {
      final elapsed = time - at!;
      if (elapsed < 500) return;
      down.add(math.max(0, bytes - downloaded) * 1000 / elapsed);
      up.add(math.max(0, sent - uploaded) * 1000 / elapsed);
      if (down.length > 60) {
        down.removeAt(0);
        up.removeAt(0);
      }
      maxDown = math.max(maxDown, down.last.round());
      maxUp = math.max(maxUp, up.last.round());
    }
    at = time;
    downloaded = bytes;
    uploaded = sent;
  }
}

JsonObject _object(Object? value) => value as JsonObject;
List<JsonObject> _rows(Object? value) => (value as List).cast<JsonObject>();

/// v1 列表只含协议状态。文件映射、原始地址和创建时间由宿主按实例号保管。
class KernelTasks {
  KernelTasks(this.http, this.clientId, this.files);
  final EngineHttp http;
  final String clientId;
  final KernelFiles? files;
  final _records = <KernelId, JsonObject>{};
  final _failed = <KernelId, String>{};
  final _speed = <KernelId, _Speed>{};
  final _binding = <KernelId>{};
  final _clock = Stopwatch()..start();
  int ratio = 0;
  bool sharing = true;
  bool _configured = false;
  List<String> trackers = const [];

  Future<List<JsonObject>> _list() => http.read('v1/tasks', null, _rows);

  Future<void> initialize() async {
    await files?.initialize();
    for (final row in await _list()) {
      final id = kernelId(row['task_id']);
      final task = row['view']['task'];
      if (files == null || task['deleting'] == true) continue;
      try {
        final record = await files!.read(id);
        if (record == null) {
          _failed[id] = '缺少本机来源记录，无法恢复下载';
          continue;
        }
        _records[id] = record;
        if (row['view']['recovery_blocked'] == true) continue;
        final detail = await http.read('v1/tasks/detail', taskRef(id), _object);
        await _recover(id, detail, record);
      } catch (error) {
        if (error is FileSystemException) {
          http.onStorageError?.call(hostFileError('restore', error, task: id.$2));
        }
        _failed[id] = '恢复下载来源失败，请检查文件及目录';
      }
    }
  }

  // 启动只补未授权的来源。终止失败后必须由用户明确重试，避免轮询列表时无限重启。
  Future<void> _recover(KernelId id, JsonObject detail, JsonObject record, {bool retry = false}) async {
    if (record['source']['kind'] == 'public_magnet' && detail['view']['task']['selected_size'] != null) {
      record = await bindMagnet(http, files!, id, record, committed: true);
      _records[id] = record;
    }
    if (detail['state'] == 'AwaitingSource' || (retry && detail['state'] == 'Failed')) {
      await restoreSource(http, id, record);
      if (retry) {
        final check = await http.read('v1/tasks/detail', taskRef(id), _object);
        if (check['state'] == 'Failed' || check['state'] == 'AwaitingSource') {
          throw EngineRequestError(5, '任务未能启动，请检查下载来源和文件权限');
        }
      }
    }
  }

  Future<void> _apply(KernelId id, JsonObject task) async {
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
    if (task['manual_stop'] == sharing) {
      await _command({
        'Sharing': [taskRef(id)['task_id'], sharing],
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
    trackers = List.unmodifiable(trackerUrls);
    final changed = !_configured || ratio != shareRatio || sharing != enabled;
    ratio = shareRatio;
    sharing = enabled;
    if (changed) {
      _configured = false;
      for (final row in await _list()) {
        if (row['view']['recovery_blocked'] == true) continue;
        await _apply(kernelId(row['task_id']), row['view']['task'] as JsonObject);
      }
      _configured = true;
    }
  }

  Future<void> _command(JsonObject command) async {
    final r = await http.command(command);
    if (!r.isSuccess) throw EngineRequestError(r.code, r.message);
  }

  Future<DwResult<void>> addLink(String link, String directory) async {
    final root = await downloadDirectory(directory);
    if (_records.values.any((r) => r['link'] == link && r['path'] == root)) {
      return const DwResult(code: 0);
    }
    if (link.toLowerCase().startsWith('magnet:')) {
      final uri = Uri.parse(link);
      var address = link;
      final existing = uri.queryParametersAll['tr'] ?? const <String>[];
      for (final tracker in trackers.where((s) => !existing.contains(s))) {
        address += '&tr=${Uri.encodeQueryComponent(tracker)}';
      }
      return _add(
        {'kind': 'public_magnet', 'uri': address, 'directory': root},
        {'name': displayName(uri.queryParameters['dn']), 'path': root, 'link': link},
      );
    }
    final ed = link.toLowerCase().startsWith('ed2k://');
    final name = linkFileName(link, ed2k: ed);
    final output = p.join(root, name);
    final source = ed
        ? {'kind': 'ed2k', 'link': link, 'output': await unusedPath(output)}
        : {'kind': 'http', 'url': link, 'output': output};
    return _add(source, {'name': p.basename(source['output']!), 'path': root, 'link': link});
  }

  Future<TorrentPreview> preview(String path) async {
    final file = File(path);
    final hash = (await sha256.bind(file.openRead()).first).toString();
    final items = torrentFiles(await http.read('v1/bt/files', {'torrent_path': file.absolute.path}, _object));
    return (infoHash: hash, name: torrentTitle(items, p.basenameWithoutExtension(path)), files: items);
  }

  Future<DwResult<void>> addTorrent(String path, String? fingerprint, String directory, List<int>? indexes) async {
    final meta = await preview(path);
    if (fingerprint != null && fingerprint != meta.infoHash) throw const FormatException('种子已改变，请重新选择');
    final selected = indexes?.toSet();
    if (selected != null && selected.length != indexes!.length) throw const FormatException('种子文件索引重复');
    final root = await downloadDirectory(directory);
    final outputs = await torrentOutputs(root, meta.files, meta.name, selected: selected);
    return _add({
      'kind': 'torrent',
      'torrent_path': File(path).absolute.path,
      'outputs': outputs,
    }, torrentLayout(root, outputs, meta.files, meta.infoHash));
  }

  Future<DwResult<void>> _add(JsonObject source, JsonObject record) async {
    final result = await http.call('v1/tasks/add', {'source': source, 'paused': true}, _object);
    if (!result.isSuccess) return DwResult(code: result.code, message: result.message);
    final id = kernelId(result.data!['task_id']);
    if (_records.containsKey(id)) return const DwResult(code: 0);
    if (source['kind'] == 'http') {
      final output = result.data!['output'] as String;
      record.addAll({'path': p.dirname(output), 'name': p.basename(output)});
      source.remove('output');
    }
    try {
      if (source['kind'] == 'torrent' && files != null) {
        final archive = files!.archive(id);
        await File(source['torrent_path'] as String).copy(archive);
        if ((await sha256.bind(File(archive).openRead()).first).toString() != record['key']) {
          throw const FormatException('种子已改变');
        }
        source['torrent_path'] = archive;
      }
      record.addAll({'source': source, 'created': DateTime.now().millisecondsSinceEpoch});
      await files?.write(id, record);
      _records[id] = record;
      _failed.remove(id);
    } catch (_) {
      _failed[id] = '无法保存恢复信息，任务保持暂停';
      rethrow;
    }
    if (source['kind'] != 'http') {
      await _apply(id, {'protocol': 'P2P', 'policy': 'Unlimited', 'manual_stop': false});
    }
    return http.command({
      'Resume': {'Task': taskRef(id)['task_id']},
    });
  }

  Future<void> _bind(KernelId id) async {
    final record = _records[id];
    if (files == null || record == null || record['source']['kind'] != 'public_magnet' || !_binding.add(id)) return;
    try {
      _records[id] = await bindMagnet(http, files!, id, record, committed: false);
    } catch (error) {
      if (error is FileSystemException) {
        http.onStorageError?.call(hostFileError('bind', error, task: id.$2));
      }
      _failed[id] = '无法绑定磁链文件，请检查目标目录';
    } finally {
      _binding.remove(id);
    }
  }

  Future<DwResult<void>> control(String action, TaskKey key) async {
    final id = key.kernelId;
    if (id == null || key.clientId != clientId) return const DwResult(code: 3, message: '任务标识无效');
    if (action == 'Resume') {
      final state = await http.call('v1/tasks/detail', taskRef(id), _object);
      if (!state.isSuccess) return DwResult(code: state.code, message: state.message);
      final detail = state.data!;
      if (detail['view']['recovery_blocked'] == true) {
        return const DwResult(code: 5, message: _storageBlocked);
      }
      if (detail['state'] == 'Failed' && detail['view']['task']['protocol'] == 'Http') {
        return http.call<void>('v1/tasks/retry-http', taskRef(id), (_) {});
      }
      if (_failed.containsKey(id) || detail['state'] == 'AwaitingSource' || detail['state'] == 'Failed') {
        try {
          final record = _records[id] ?? await files?.read(id);
          if (record == null) return const DwResult(code: 5, message: '缺少本机来源记录，无法恢复下载');
          _records[id] = record;
          await _recover(id, detail, record, retry: true);
          _failed.remove(id);
        } on EngineRequestError catch (error) {
          return DwResult(code: error.code, message: error.message);
        }
      }
    }
    final wireId = taskRef(id)['task_id'];
    final remove = action == 'Remove' || action == 'Purge';
    final result = await http.command({
      action: remove ? wireId : {'Task': wireId},
    });
    if (remove && result.isSuccess) {
      _records.remove(id);
      _failed.remove(id);
      _speed.remove(id);
      await files?.remove(id);
    }
    return result;
  }

  Future<List<TaskSnapshot>> list() async {
    final rows = await _list();
    final result = <TaskSnapshot>[];
    final live = <KernelId>{};
    for (final row in rows) {
      final id = kernelId(row['task_id']);
      live.add(id);
      final task = row['view']['task'];
      // P2P 终止失败由列表批量提供。已完成的任务无需逐条查询连接详情。
      if (row['state'] != 'Failed' &&
          row['view']['recovery_blocked'] != true &&
          task['paused'] != true &&
          task['deleting'] != true &&
          task['download'] != 'Completed' &&
          (task['download'] == 'Queued' || _records[id]?['source']['kind'] == 'public_magnet')) {
        final detail = await http.call('v1/tasks/detail', taskRef(id), _object);
        if (detail.isSuccess) {
          row['state'] = detail.data!['state'];
          if (row['state'] == 'AwaitingLayout' && !_failed.containsKey(id)) await _bind(id);
        }
      }
      result.add(_snapshot(row));
    }
    _speed.removeWhere((id, _) => !live.contains(id));
    return result;
  }

  TaskSnapshot _snapshot(JsonObject row, {bool detail = false}) {
    final id = kernelId(row['task_id']);
    final view = row['view'] as JsonObject;
    final task = view['task'] as JsonObject;
    final record = _records[id];
    final kind = switch (task['protocol']) {
      'Http' => kKeyTypeHttp,
      'Bt' => kKeyTypeBt,
      'Ed2k' => kKeyTypeEd2k,
      _ => throw const FormatException('未知任务协议'),
    };
    final link = record?['link'] as String? ?? '';
    final key = TaskKey(
      clientId: clientId,
      keyType: kind,
      kernelId: id,
      naturalKey: record?['key'] as String? ?? (link.isEmpty ? '${id.$1}-${id.$2}' : link),
    );
    final state = row['state'];
    final blocked = view['recovery_blocked'] == true;
    final failureKind = switch (state) {
      _ when blocked => 'recovery_blocked',
      _ when _failed.containsKey(id) => 'source',
      'Failed' when task['download'] == 'Completed' && kind != kKeyTypeHttp => 'sharing',
      'Failed' => 'kernel',
      _ => null,
    };
    final failed = switch (failureKind) {
      'recovery_blocked' => _storageBlocked,
      'source' => _failed[id],
      'sharing' => '文件已下载完成，分享失败，请检查来源和网络后重试',
      'kernel' => '下载失败',
      _ => null,
    };
    final status = switch (task['download']) {
      _ when task['deleting'] == true => TaskStatus.deleting,
      _ when failed != null => TaskStatus.error,
      'Completed' => TaskStatus.completed,
      _ when task['paused'] == true || view['global_paused'] == true || view['protocol_paused'] == true =>
        TaskStatus.paused,
      _ when state == 'Resolving' || state == 'AwaitingLayout' => TaskStatus.resolving,
      'Paused' || 'Stopping' => TaskStatus.paused,
      'Active' => TaskStatus.downloading,
      _ => TaskStatus.queued,
    };
    final now = DateTime.now().millisecondsSinceEpoch;
    final done = task['written'] as int;
    final total = task['selected_size'] as int? ?? ((task['size'] as int) > 0 ? task['size'] as int : -1);
    final speed = _speed.putIfAbsent(id, _Speed.new);
    speed.record(_clock.elapsedMilliseconds, done, (task['uploaded'] as num).toInt());
    final output = row['output'] as String?;
    final name = record?['name'] as String? ?? (output == null ? '${task['protocol']} #${id.$2}' : p.basename(output));
    return TaskSnapshot(
      key: key,
      name: name,
      savePath: record?['path'] as String? ?? (output == null ? '' : p.dirname(output)),
      extension: p.extension(name).replaceFirst('.', ''),
      isDirectory: record?['directory'] == true,
      magnetLink: kind == kKeyTypeBt ? link : '',
      status: status,
      totalDone: done,
      totalSize: total,
      downloadRate: speed.down.lastOrNull?.round() ?? 0,
      uploadRate: speed.up.lastOrNull?.round() ?? 0,
      uploadedBytes: (task['uploaded'] as num).toInt(),
      connections: (row['connections'] as List?)?.length,
      share: task['share'] as String?,
      failureKind: failureKind,
      downloadRateHistory: detail ? List.unmodifiable(speed.down) : const [],
      uploadRateHistory: detail ? List.unmodifiable(speed.up) : const [],
      maxDownloadRate: speed.maxDown,
      maxUploadRate: speed.maxUp,
      createdAtMs: record?['created'] as int? ?? 0,
      modifiedAtMs: now,
      isDelete: false,
      lastError: failed ?? '',
    );
  }

  // 预分配的文件长度不能代表下载进度。只用内核确认的写入量。
  Future<List<TaskFile>> directory(String path) async {
    final owners = <String, FileOwner>{};
    for (final row in await _list()) {
      final id = kernelId(row['task_id']);
      final record = _records[id];
      if (record == null || record['source']['kind'] == 'public_magnet') continue;
      final snapshot = _snapshot(row);
      final paths =
          (record['source']['outputs'] as List?)?.cast<String?>() ?? [p.join(snapshot.savePath, snapshot.name)];
      final lengths = (record['lengths'] as List?)?.cast<int>() ?? [snapshot.totalSize];
      final ids = (record['file_ids'] as List?)?.cast<int>();
      for (final (index, output) in paths.indexed) {
        if (output == null) continue;
        final size = lengths[index];
        owners[output] = (
          key: snapshot.key,
          index: snapshot.key.keyType == kKeyTypeBt ? (ids?[index] ?? index) : -1,
          size: size,
          done: row['view']['task']['download'] == 'Completed'
              ? size
              : paths.length == 1
              ? snapshot.totalDone
              : null,
        );
      }
    }
    return readDirectory(path, owners);
  }

  Future<DwResult<TaskDetails>> detail(TaskKey key) async {
    final id = key.kernelId;
    if (id == null || key.clientId != clientId) return const DwResult(code: 3, message: '任务标识无效');
    return http.call('v1/tasks/detail', taskRef(id), (data) {
      final record = _records[id];
      final row = _object(data);
      final snapshot = _snapshot(row, detail: true);
      final source = record?['source'] as JsonObject?;
      final paths = (source?['outputs'] as List?)?.cast<String?>() ?? const [];
      final sizes = (record?['lengths'] as List?)?.cast<int>() ?? const [];
      final files = <TaskFile>[];
      final ids = (record?['file_ids'] as List?)?.cast<int>();
      for (final (index, path) in paths.indexed) {
        if (path == null) continue;
        final done = row['view']['task']['download'] == 'Completed'
            ? sizes[index]
            : paths.length == 1
            ? snapshot.totalDone
            : null;
        files.add(
          localFile(
            path,
            sizes[index],
            index: ids?[index] ?? index,
            done: done,
            relative: p.relative(path, from: snapshot.savePath),
          ),
        );
      }
      if (key.keyType != kKeyTypeBt && snapshot.savePath.isNotEmpty) {
        files.add(
          localFile(p.join(snapshot.savePath, snapshot.name), snapshot.totalSize, index: -1, done: snapshot.totalDone),
        );
      }
      return (snapshot: snapshot, files: files, torrentPath: source?['torrent_path'] as String? ?? '');
    });
  }
}
