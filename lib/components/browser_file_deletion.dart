import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../engine/download_engine_binding.dart';
import '../log_manager.dart';
import '../task_manager.dart';

const _storage = MethodChannel('leopard/storage');

/// 仅系统明确返回 false 才可在确认后永久删除。未知、检测异常都只尝试回收。
Future<Set<String>> permanentDeletePaths(List<TaskFile> files) async {
  final paths = <String>{};
  for (final file in files) {
    try {
      if (await _storage.invokeMethod<bool>('canTrash', file.fullPath) == false) {
        paths.add(file.fullPath);
      }
    } on Exception catch (error) {
      LogManager.instance.w('[文件] 检测回收站失败 directory=${file.isDirectory} type=${error.runtimeType}');
    }
  }
  return paths;
}

/// 父目录已经包含所有后代，只对最外层选中项执行一次删除。
List<TaskFile> deletionTargets(List<TaskFile> files) {
  final folders = {
    for (final file in files)
      if (file.isDirectory) file.fullPath,
  };
  final seen = <String>{};
  return files.where((file) {
    if (!seen.add(file.fullPath)) return false;
    var path = file.fullPath;
    while (p.dirname(path) != path) {
      path = p.dirname(path);
      if (folders.contains(path)) return false;
    }
    return true;
  }).toList();
}

typedef FileOwnershipGuard = Future<void> Function(List<String> paths, Future<void> Function(Set<String>) action);

/// 确认后再核对路径归属。文件浏览只处理无主文件，任务文件必须从任务页清除。
Future<List<String>> deleteBrowserFiles(
  String root,
  List<TaskFile> files, {
  required String resolvedRoot,
  Set<String> permanent = const {},
  bool directChildrenOnly = false,
  FileOwnershipGuard guard = DownloadEngineBinding.withFileOwnership,
}) async {
  final failures = <String>[];
  final targets = <String, TaskFile>{};
  for (final file in files) {
    final path = file.fullPath;
    if (!p.isAbsolute(root) ||
        !p.isAbsolute(resolvedRoot) ||
        !p.isAbsolute(path) ||
        !p.isWithin(root, path) ||
        p.normalize(path) != path ||
        (directChildrenOnly && (!p.equals(p.dirname(path), root) || file.resolvedParent != resolvedRoot))) {
      failures.add('${file.name}：位置已变更');
      continue;
    }
    final target = p.join(resolvedRoot, p.relative(path, from: root));
    // 核对前已消失的路径无需处理，避免误删查询期间新建的文件。
    try {
      if (!await _matchesFile(root, resolvedRoot, target, file)) continue;
    } on FileSystemException catch (error) {
      failures.add('${file.name}：${error.message}');
      continue;
    }
    // 重复项只处理一次，任一副本带有任务标记都视为受保护。
    if (!targets.containsKey(target) || file.taskKey != null) targets[target] = file;
  }
  if (targets.isEmpty) return failures;
  try {
    await guard(targets.keys.toList(), (owned) async {
      final managedRoots = [
        for (final task in TaskManager.instance.tasks)
          if (task.key?.kernelId != null && task.savePath.isNotEmpty && task.rootName.isNotEmpty)
            p.join(task.savePath, task.rootName),
      ];
      for (final entry in targets.entries) {
        final target = entry.key;
        final file = entry.value;
        // 顶层任务目录还可能有暂未登记的文件，不能仅依赖文件列表或详情的选中状态。
        if (file.taskKey != null ||
            owned.contains(target) ||
            managedRoots.any(
              (item) => p.equals(item, target) || p.isWithin(item, target) || p.isWithin(target, item),
            )) {
          failures.add('${file.name} 仍属于下载任务，请从任务列表删除');
          continue;
        }
        try {
          await _deleteFile(root, resolvedRoot, target, file, permanent.contains(file.fullPath));
        } on Exception catch (error) {
          failures.add('${file.name}：$error');
        }
      }
    });
  } catch (error) {
    LogManager.instance.w('[文件] 核对文件归属失败 type=${error.runtimeType}');
    for (final file in targets.values) {
      failures.add('${file.name}：无法确认文件归属，请刷新后重试');
    }
  }
  return failures;
}

Future<bool> _matchesFile(String root, String resolvedRoot, String target, TaskFile file) async {
  // 根目录可以是沙盒入口链接。核对后的实际路径必须与准备删除的路径相同。
  if (!p.equals(await Directory(root).resolveSymbolicLinks(), resolvedRoot)) {
    throw const FileSystemException('根目录已变更');
  }
  var parent = resolvedRoot;
  final segments = p.split(p.relative(target, from: resolvedRoot));
  for (final child in segments) {
    if (await FileSystemEntity.type(parent, followLinks: false) != FileSystemEntityType.directory) {
      throw const FileSystemException('目录已变更');
    }
    parent = p.join(parent, child);
  }
  final type = await FileSystemEntity.type(target, followLinks: false);
  if (type == FileSystemEntityType.notFound) return false;
  final expected = file.isDirectory ? FileSystemEntityType.directory : FileSystemEntityType.file;
  if (type != expected) {
    throw const FileSystemException('文件类型已变更');
  }
  return true;
}

Future<void> _deleteFile(String root, String resolvedRoot, String target, TaskFile file, bool permanent) async {
  if (!await _matchesFile(root, resolvedRoot, target, file)) return;
  if (!permanent) {
    if (await _storage.invokeMethod<bool>('moveToTrash', target) != true) {
      throw const FileSystemException('移入回收站失败');
    }
  } else if (file.isDirectory) {
    await Directory(target).delete(recursive: true);
  } else {
    await File(target).delete();
  }
}
