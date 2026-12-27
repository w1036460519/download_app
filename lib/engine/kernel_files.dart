import 'package:flutter/foundation.dart' show kIsWeb;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../playback_history.dart';
import 'engine_http.dart';
import 'models/task_file.dart';
import 'models/task_snapshot.dart';

typedef KernelId = (Object, int);

KernelId kernelId(Object? value) {
  if (value case [int namespace, int sequence]) return (namespace, sequence);
  if (value case [BigInt namespace, int sequence]) return (namespace, sequence);
  throw const FormatException('无效的内核任务号');
}

JsonObject taskRef(KernelId id) => {
  'task_id': [id.$1, id.$2],
};

/// Windows 的规范化路径可能带扩展前缀。比较目录时统一表示，展示时保留内核原路径。
String outputComparisonPath(String value, {p.Context? context}) {
  final paths = context ?? p.context;
  if (paths.style != p.Style.windows) return value;
  if (value.startsWith(r'\\?\UNC\')) return r'\\' + value.substring(8);
  if (value.startsWith(r'\\?\') && value.length >= 7 && value[5] == ':' && value[6] == r'\') {
    return value.substring(4);
  }
  return value;
}

// 远端内核返回的绝对路径使用设备自身的路径规则。
p.Context outputPaths(String root) =>
    root.startsWith(r'\\') || RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(root) ? p.windows : p.posix;

String relativeOutput(String root, String output, {p.Context? context}) {
  final paths = context ?? outputPaths(root);
  final base = outputComparisonPath(root, context: paths);
  final path = outputComparisonPath(output, context: paths);
  if (!paths.isAbsolute(base) || !paths.isAbsolute(path) || !paths.isWithin(base, paths.normalize(path))) {
    throw const FormatException('实际输出不在原下载目录内');
  }
  return paths.relative(path, from: base);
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

Future<String> downloadDirectory(String path) async {
  if (kIsWeb) return path;
  if (!p.isAbsolute(path)) throw const FormatException('需要绝对下载目录');
  return (await Directory(path).create(recursive: true)).resolveSymbolicLinks();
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
    final id = entry['file_id'];
    if (id is! int || id < 0 || !ids.add(id)) throw const FormatException('种子文件索引无效');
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

TaskFile localFile(
  String path,
  int size, {
  required int index,
  int? done,
  bool directory = false,
  int? modified,
  String? relative,
  String? resolvedParent,
  TaskKey? key,
}) {
  final name = outputPaths(path).basename(path);
  final record = PlaybackHistory.instance.lookup(path, size);
  return TaskFile(
    fileIndex: index,
    taskId: key?.naturalKey,
    taskKey: key,
    name: name,
    path: relative ?? name,
    fullPath: path,
    resolvedParent: resolvedParent,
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
  if (kIsWeb) return [];
  if (!p.isAbsolute(path)) throw const FormatException('目录必须为绝对路径');
  final files = <TaskFile>[];
  final root = await Directory(path).resolveSymbolicLinks();
  await for (final file in Directory(path).list(followLinks: false)) {
    if (file is Link) continue;
    if (file is File && !owners.containsKey(file.path) && _partsName.hasMatch(p.basename(file.path))) continue;
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.directory && stat.type != FileSystemEntityType.file) continue;
    final owner = owners[outputComparisonPath(p.join(root, p.basename(file.path)))];
    files.add(
      localFile(
        file.path,
        owner?.size ?? stat.size,
        index: owner?.index ?? -1,
        resolvedParent: root,
        done: owner?.done,
        key: owner?.key,
        directory: file is Directory,
        modified: stat.modified.millisecondsSinceEpoch,
      ),
    );
  }
  return files;
}
