import 'package:path/path.dart' as p;

import 'engine_http.dart';
import 'kernel_files.dart';
import 'models/task_file.dart';

/// 普通种子和磁链共用文件顺序。过滤填充后，原始文件编号可能不连续。
JsonObject torrentLayout(String root, List<String?> outputs, List<TaskFile> items, String key) {
  if (outputs.length != items.length || !outputs.any((path) => path != null)) {
    throw const FormatException('种子文件映射不完整');
  }
  return {
    'path': root,
    'name': p.split(p.relative(outputs.whereType<String>().first, from: root)).first,
    'directory': items.length > 1,
    'file_ids': items.map((f) => f.fileIndex).toList(),
    'lengths': items.map((f) => f.totalSize).toList(),
    'key': key,
  };
}

/// 内核在归档种子后提交布局。提交结果不明时只复查，不能再次分配重名路径。
Future<JsonObject> bindMagnet(
  EngineHttp http,
  KernelFiles files,
  KernelId id,
  JsonObject record, {
  required bool committed,
}) async {
  final source = record['source'] as JsonObject;
  final root = source['directory'] as String;
  final archive = files.archive(id);
  final request = {...taskRef(id), 'uri': source['uri']};
  final meta = await http.read('v1/bt/files', {
    ...request,
    if (committed) ...{'directory': root, 'torrent_path': archive},
  }, (data) => data as JsonObject);
  final items = torrentFiles(meta);
  final List<String?> outputs;
  if (committed) {
    outputs = (meta['outputs'] as List).cast<String?>();
    if (outputs.whereType<String>().any((path) => !p.isAbsolute(path) || !p.isWithin(root, path))) {
      throw const FormatException('磁链输出不在原下载目录内');
    }
  } else {
    final selected = items.where((f) => f.selected != false).map((f) => f.fileIndex).toSet();
    outputs = await torrentOutputs(root, items, torrentTitle(items, 'BT-${id.$2}'), selected: selected);
    final result = await http.call<void>('v1/bt/bind', {
      ...taskRef(id),
      'torrent_path': archive,
      'outputs': outputs,
    }, (_) {});
    if (!result.isSuccess) {
      final check = await http.call('v1/tasks/detail', taskRef(id), (data) => data as JsonObject);
      if (check.data?['view']?['task']?['selected_size'] == null) {
        throw EngineRequestError(result.code, result.message);
      }
      return bindMagnet(http, files, id, record, committed: true);
    }
  }
  final updated = {
    ...record,
    ...torrentLayout(root, outputs, items, record['link'] as String),
    'source': {...source, 'kind': 'bound_magnet', 'torrent_path': archive, 'outputs': outputs},
  };
  await files.write(id, updated);
  return updated;
}

/// 恢复只接受原实例的回执，不允许在任务被删除后误操作同一来源的新任务。
Future<void> restoreSource(EngineHttp http, KernelId id, JsonObject record) async {
  await http.read<void>('v1/tasks/restore', {...taskRef(id), 'source': record['source']}, (data) {
    if (kernelId((data as JsonObject)['task_id']) != id) {
      throw const FormatException('恢复回执与任务不匹配');
    }
  });
}
