import '../../engine/models/task_file.dart';

// 展示顺序与原始文件索引分离，折叠目录不影响勾选。
class DesktopFileEntry {
  DesktopFileEntry(this.name, this.depth, [this.parent]);
  final DesktopFileEntry? parent;
  String get relativePath => depth == 0 ? name : '${parent!.relativePath}/$name';
  final String name;
  final int depth;
  // 叶子在当前列表中的位置，和种子内的 fileIndex 无关。
  int? listIndex;
  final children = <DesktopFileEntry>[];
  final folders = <String, DesktopFileEntry>{};
  final files = <TaskFile>[];
  bool expanded = true;
  bool get directory => children.isNotEmpty;
  int get size => files.fold(0, (n, f) => n + f.totalSize);
  Iterable<DesktopFileEntry> visible() sync* {
    for (final child in children) {
      yield child;
      if (child.expanded) yield* child.visible();
    }
  }

  // 忽略唯一的顶层包装目录，仍保留文件原始路径和索引。
  DesktopFileEntry get displayRoot => children.length == 1 && children.single.directory ? children.single : this;

  factory DesktopFileEntry.fromFiles(List<TaskFile> files) {
    final root = DesktopFileEntry('', -1);
    for (final (i, file) in files.indexed) {
      root._insert(file, i);
      root.files.add(file);
    }
    return root;
  }

  void _insert(TaskFile file, int index) {
    var parent = this;
    final parts = file.path.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).toList();
    for (final name in parts.take(parts.isEmpty ? 0 : parts.length - 1)) {
      parent = parent.folders.putIfAbsent(name, () {
        final node = DesktopFileEntry(name, parent.depth + 1, parent);
        parent.children.add(node);
        return node;
      });
      parent.files.add(file);
    }
    parent.children.add(
      DesktopFileEntry(file.name, parent.depth + 1, parent)
        ..listIndex = index
        ..files.add(file),
    );
  }
}
