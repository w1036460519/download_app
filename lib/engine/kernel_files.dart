import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../playback_history.dart';
import 'engine_http.dart';
import 'models/task_file.dart';
import 'models/task_snapshot.dart';

typedef KernelId = (int, int);

KernelId kernelId(Object? value) {
  if (value case [int namespace, int sequence]) return (namespace, sequence);
  throw const FormatException('无效的内核任务号');
}

JsonObject taskRef(KernelId id) => {
  'task_id': [id.$1, id.$2],
};

String displayName(String? value) {
  final name = (value ?? '').replaceAll(RegExp(r'[/\\:\x00-\x1f]'), '_').trim();
  return name.isEmpty || name == '.' || name == '..' ? '磁力链接' : name;
}

String safeName(String value) {
  if (value.trim().isEmpty ||
      value == '.' ||
      value == '..' ||
      value.contains(RegExp(r'[/\\:\x00-\x1f]')) ||
      p.isAbsolute(value)) {
    throw const FormatException('文件名称无效');
  }
  return value;
}

String linkFileName(String link, {required bool ed2k}) {
  if (ed2k) {
    final fields = link.split('|');
    if (fields.length < 6 || fields[1] != 'file') throw const FormatException('无效的 ED2K 文件链接');
    return safeName(Uri.decodeComponent(fields[2]));
  }
  final uri = Uri.parse(link);
  if (!{'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) throw const FormatException('下载地址无效');
  final name = uri.pathSegments.lastOrNull;
  if (name == null || name.trim().isEmpty) return 'download';
  return safeName(name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_'));
}

Future<String> downloadDirectory(String path) async {
  if (!p.isAbsolute(path)) throw const FormatException('需要绝对下载目录');
  return (await Directory(path).create(recursive: true)).resolveSymbolicLinks();
}

Future<String> unusedPath(String path) async {
  final stem = p.withoutExtension(path);
  final suffix = p.extension(path);
  for (var i = 0; i < 10000; i++) {
    final candidate = i == 0 ? path : '$stem ($i)$suffix';
    if (await FileSystemEntity.type(candidate, followLinks: false) == FileSystemEntityType.notFound) return candidate;
  }
  throw const FormatException('重名文件过多');
}

List<TaskFile> torrentFiles(JsonObject meta) {
  final files = <TaskFile>[];
  final paths = <String>{};
  final ids = <int>{};
  for (final entry in meta['files'] as List) {
    final parts = (entry['path'] as List).cast<String>().map(safeName).toList();
    if (parts.isEmpty) throw const FormatException('无效的种子文件路径');
    final relative = p.joinAll(parts);
    if (!paths.add(relative)) throw const FormatException('种子文件路径重复');
    final id = entry['file_id'] as int? ?? files.length;
    if (id < 0 || !ids.add(id)) throw const FormatException('种子文件索引无效');
    files.add(
      TaskFile(
        fileIndex: id,
        name: parts.last,
        path: relative,
        totalSize: entry['length'] as int,
        selected: entry['selected'] as bool?,
      ),
    );
  }
  if (files.isEmpty) throw const FormatException('空种子');
  return files;
}

String torrentTitle(List<TaskFile> files, String fallback) {
  final first = p.split(files.first.path).first;
  return files.every((f) => p.split(f.path).first == first) ? first : safeName(fallback);
}

/// 多文件种子在新目录中展开，检查每一级目录，禁止跟随已有软链接。
Future<List<String?>> torrentOutputs(String directory, List<TaskFile> files, String title, {Set<int>? selected}) async {
  final ids = files.map((f) => f.fileIndex).toSet();
  if (selected != null && (selected.isEmpty || !ids.containsAll(selected))) {
    throw const FormatException('所选种子文件无效');
  }
  final root = await downloadDirectory(directory);
  if (files.length == 1) return [await unusedPath(p.join(root, files.first.name))];
  final base = await unusedPath(p.join(root, safeName(title)));
  final parts = files.map((f) => p.split(f.path)).toList();
  final common = parts.every((item) => item.length > 1 && item.first == parts.first.first);
  final outputs = <String?>[];
  final made = <String>{};
  for (final (index, item) in parts.indexed) {
    if (selected != null && !selected.contains(files[index].fileIndex)) {
      outputs.add(null);
      continue;
    }
    var parent = base;
    for (int i = common ? 1 : 0; i < item.length; i++) {
      if (made.add(parent)) {
        if (await FileSystemEntity.type(parent, followLinks: false) != FileSystemEntityType.notFound) {
          throw const FormatException('种子目标目录已存在');
        }
        await Directory(parent).create();
        if (!p.isWithin(root, await Directory(parent).resolveSymbolicLinks())) {
          throw const FormatException('种子目标目录无效');
        }
      }
      parent = p.join(parent, item[i]);
    }
    outputs.add(parent);
  }
  return outputs;
}

TaskFile localFile(
  String path,
  int size, {
  required int index,
  int? done,
  bool directory = false,
  int? modified,
  String? relative,
  TaskKey? key,
}) {
  final record = PlaybackHistory.instance.lookup(path, size);
  return TaskFile(
    fileIndex: index,
    taskId: key?.naturalKey,
    taskKey: key,
    name: p.basename(path),
    path: relative ?? p.basename(path),
    fullPath: path,
    isDirectory: directory,
    totalSize: size,
    totalDone: done,
    modifiedAtMs: modified,
    selected: index >= 0 ? true : null,
    playbackPositionMs: record?.positionMs ?? 0,
    playbackDurationMs: record?.durationMs ?? 0,
  );
}

typedef FileOwner = ({TaskKey key, int index, int size, int? done});

final _partsName = RegExp(r'^\.\d+-\d+(?: \(\d+\))?\.parts$');

Future<List<TaskFile>> readDirectory(String path, Map<String, FileOwner> owners) async {
  if (!p.isAbsolute(path)) throw const FormatException('目录必须为绝对路径');
  final files = <TaskFile>[];
  final root = await Directory(path).resolveSymbolicLinks();
  await for (final file in Directory(path).list(followLinks: false)) {
    if (file is Link) continue;
    if (file is File && !owners.containsKey(file.path) && _partsName.hasMatch(p.basename(file.path))) continue;
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.directory && stat.type != FileSystemEntityType.file) continue;
    final owner = owners[p.join(root, p.basename(file.path))];
    files.add(
      localFile(
        file.path,
        owner?.size ?? stat.size,
        index: owner?.index ?? -1,
        done: owner?.done,
        key: owner?.key,
        directory: file is Directory,
        modified: stat.modified.millisecondsSinceEpoch,
      ),
    );
  }
  return files;
}

/// 私有目录按任务实例保存恢复授权。令牌、代理密码不会写入记录。
class KernelFiles {
  KernelFiles(String root, String client)
    : directory = p.join(root, 'kernel-trial', 'sources-${sha256.convert(utf8.encode(client))}');
  final String directory;

  Future<void> initialize() async {
    if (await FileSystemEntity.type(directory, followLinks: false) == FileSystemEntityType.notFound) {
      await Directory(directory).create();
    }
    if (await FileSystemEntity.type(directory, followLinks: false) != FileSystemEntityType.directory) {
      throw const FormatException('来源目录无效');
    }
  }

  String archive(KernelId id) => p.join(directory, '${id.$1}-${id.$2}.torrent');
  File _record(KernelId id) => File(p.join(directory, '${id.$1}-${id.$2}.json'));

  Future<JsonObject?> read(KernelId id) async {
    final file = _record(id);
    if (await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file) return null;
    final data = jsonDecode(await file.readAsString()) as JsonObject;
    if (kernelId(data['task_id']) != id || data['source'] is! JsonObject) throw const FormatException('恢复记录不匹配');
    return data;
  }

  Future<void> write(KernelId id, JsonObject data) async {
    final temp = await Directory(directory).createTemp();
    try {
      final file = File(p.join(temp.path, 'source.json'));
      await file.writeAsString(jsonEncode({...taskRef(id), ...data}), flush: true);
      await file.rename(_record(id).path);
    } finally {
      await temp.delete(recursive: true);
    }
  }

  Future<void> remove(KernelId id) async {
    for (final file in [_record(id), File(archive(id))]) {
      if (await file.exists()) await file.delete();
    }
  }
}
