import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../engine/models/task_file.dart';
import '../../log_manager.dart';
import '../../settings_manager.dart';

class BrowserNode {
  BrowserNode(this.file, this.depth);
  final TaskFile file;
  final int depth;
  List<BrowserNode>? _children;
  bool get expanded => _children != null;
  bool loading = false;
  bool failed = false;
  bool get empty => expanded && !loading && !failed && _children!.isEmpty;
  int _version = 0;

  void _collapse() {
    _version++;
    for (final child in _children ?? const <BrowserNode>[]) {
      if (child.expanded) child._collapse();
    }
    _children = null;
    loading = failed = false;
  }
}

/// 只持有展开的目录。版本号使收起、刷新或切换根目录之前的读取结果失效。
class BrowserTree extends ChangeNotifier {
  BrowserNode? root;
  // macOS 沙盒的 Downloads 本身可为链接。仅根目录允许解析链接，子目录仍逐级校验。
  String? resolvedRoot;
  List<BrowserNode> rows = [];
  TaskSortMode sort = TaskSortMode.addedTime;
  bool ascending = false;
  String _query = '';
  final _selected = <BrowserNode>{};
  int get selectionCount => _selected.length;
  bool checked(BrowserNode node) => _selected.contains(node);

  // 搜索结果里仅用于展示层级的父目录不参与全选，避免连带删除未匹配的内容。
  bool selectable(BrowserNode node) => _query.isEmpty || node.file.name.toLowerCase().contains(_query);
  int _selectableCount = 0;
  bool get canSelect => _selectableCount > 0;
  bool? get checkAll => _selected.isEmpty
      ? false
      : _selected.length == _selectableCount
      ? true
      : null;

  void select(BrowserNode node) {
    if (!selectable(node)) return;
    if (!_selected.remove(node)) _selected.add(node);
    notifyListeners();
  }

  void selectAll(bool value) {
    _selected.clear();
    if (value) _selected.addAll(rows.where(selectable));
    notifyListeners();
  }

  List<TaskFile> get selection => [for (final node in _selected) node.file];

  Future<void> open(String? path, {bool refresh = false}) async {
    final expanded = <String>{};
    void remember(BrowserNode node) {
      if (!node.expanded) return;
      expanded.add(node.file.fullPath);
      node._children!.forEach(remember);
    }

    if (refresh && root != null && root!.file.fullPath == path) remember(root!);
    root?._collapse();
    root = null;
    resolvedRoot = null;
    if (path == null) {
      _update();
      return;
    }
    final node = BrowserNode(
      TaskFile(fileIndex: -1, name: p.basename(path), path: path, fullPath: path, totalSize: 0, isDirectory: true),
      -1,
    );
    root = node;
    await _expand(node, expanded);
  }

  Future<void> toggle(BrowserNode node) async {
    if (!node.file.isDirectory) return;
    if (node.expanded) {
      node._collapse();
      _update();
    } else {
      await _expand(node, const {});
    }
  }

  Future<void> _expand(BrowserNode node, Set<String> restore) async {
    final version = ++node._version;
    node._children = [];
    node.loading = true;
    _update();
    final items = <BrowserNode>[];
    final batch = <Future<BrowserNode?>>[];
    Future<void> collect() async {
      items.addAll((await Future.wait(batch)).whereType<BrowserNode>());
      batch.clear();
    }

    try {
      final directory = Directory(node.file.fullPath);
      if (node == root) {
        final resolved = await directory.resolveSymbolicLinks();
        if (node._version != version) return;
        resolvedRoot = resolved;
      }
      await for (final entity in directory.list(followLinks: false)) {
        if (node._version != version) return;
        if (entity is! Directory && entity is! File) continue;
        batch.add(_entry(entity, node.depth + 1));
        if (batch.length == 32) await collect();
      }
      await collect();
    } on FileSystemException {
      if (node._version != version) return;
      node.failed = true;
    }
    if (node._version != version) return;
    node.loading = false;
    if (!node.failed) node._children = items..sort(_compare);
    _update();
    if (restore.isEmpty || node.failed) return;
    for (final child in items) {
      if (node._version != version) return;
      if (child.file.isDirectory && restore.contains(child.file.fullPath)) await _expand(child, restore);
    }
  }

  Future<BrowserNode?> _entry(FileSystemEntity entity, int depth) async {
    final stat = await entity.stat();
    final folder = stat.type == FileSystemEntityType.directory;
    if (!folder && stat.type != FileSystemEntityType.file) return null;
    final name = p.basename(entity.path);
    return BrowserNode(
      TaskFile(
        fileIndex: -1,
        name: name,
        path: name,
        fullPath: entity.path,
        totalSize: folder ? 0 : stat.size,
        modifiedAtMs: stat.modified.millisecondsSinceEpoch,
        isDirectory: folder,
      ),
      depth,
    );
  }

  int _compare(BrowserNode a, BrowserNode b) {
    final x = a.file, y = b.file;
    if (sort != TaskSortMode.size && x.isDirectory != y.isDirectory) return x.isDirectory ? -1 : 1;
    final order = switch (sort) {
      TaskSortMode.size => x.totalSize.compareTo(y.totalSize),
      TaskSortMode.addedTime => x.modifiedAtMs!.compareTo(y.modifiedAtMs!),
      _ => x.name.toLowerCase().compareTo(y.name.toLowerCase()),
    };
    return order == 0
        ? x.name.compareTo(y.name)
        : ascending
        ? order
        : -order;
  }

  void toggleSort(TaskSortMode mode) {
    ascending = mode == sort && !ascending;
    sort = mode;
    void reorder(BrowserNode node) {
      node._children?.sort(_compare);
      node._children?.forEach(reorder);
    }

    if (root != null) reorder(root!);
    _update();
  }

  void search(String text) {
    _query = text.trim().toLowerCase();
    _update();
  }

  void _update() {
    final visible = <BrowserNode>[];
    void visit(BrowserNode node) {
      final index = visible.length;
      visible.add(node);
      node._children?.forEach(visit);
      if (_query.isNotEmpty && visible.length == index + 1 && !node.file.name.toLowerCase().contains(_query)) {
        visible.removeLast();
      }
    }

    root?._children?.forEach(visit);
    rows = visible;
    _selectableCount = _query.isEmpty ? rows.length : rows.where(selectable).length;
    if (_selected.isNotEmpty) _selected.retainAll(rows.where(selectable));
    notifyListeners();
  }

  @override
  void dispose() {
    root?._collapse();
    root = null;
    rows = [];
    _selected.clear();
    super.dispose();
  }
}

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
  return files.where((file) {
    var path = file.fullPath;
    while (p.dirname(path) != path) {
      path = p.dirname(path);
      if (folders.contains(path)) return false;
    }
    return true;
  }).toList();
}

Future<List<String>> deleteBrowserFiles(
  String root,
  List<TaskFile> files, {
  required String resolvedRoot,
  Set<String> permanent = const {},
}) async {
  final failures = <String>[];
  for (final file in files) {
    final path = file.fullPath;
    if (!p.isAbsolute(root) ||
        !p.isAbsolute(path) ||
        !p.isWithin(root, p.normalize(path)) ||
        p.normalize(path) != path) {
      failures.add('${file.name}：位置已变更');
      continue;
    }
    final parents = <String>[];
    for (var dir = p.dirname(path); !p.equals(dir, root); dir = p.dirname(dir)) {
      parents.add(dir);
    }

    try {
      if (!p.equals(await Directory(root).resolveSymbolicLinks(), resolvedRoot)) {
        throw FileSystemException('根目录已变更', root);
      }
      // 在已确认的真实目录下操作，避免后续再次经由根目录链接寻址。
      String physical(String item) => p.join(resolvedRoot, p.relative(item, from: root));
      for (final dir in [resolvedRoot, ...parents.reversed.map(physical)]) {
        if (await FileSystemEntity.type(dir, followLinks: false) != FileSystemEntityType.directory) {
          throw FileSystemException('目录已变更', dir);
        }
      }
      final target = physical(path);
      final type = await FileSystemEntity.type(target, followLinks: false);
      if (type == FileSystemEntityType.notFound) continue;
      final expected = file.isDirectory ? FileSystemEntityType.directory : FileSystemEntityType.file;
      if (type != expected) {
        failures.add('${file.name}：文件类型已变更');
      } else if (!permanent.contains(path)) {
        if (await _storage.invokeMethod<bool>('moveToTrash', target) != true) {
          failures.add('${file.name}：移入回收站失败');
        }
      } else if (file.isDirectory) {
        await Directory(target).delete(recursive: true);
      } else {
        await File(target).delete();
      }
    } on Exception catch (error) {
      failures.add('$path：$error');
    }
  }
  return failures;
}
