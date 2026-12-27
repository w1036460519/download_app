import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/browser_file_deletion.dart';
import 'package:download_app/pages/desktop/action_button.dart';
import 'package:download_app/pages/desktop/browser_tree.dart';
import 'package:download_app/pages/desktop/file_browser.dart';
import 'package:download_app/pages/desktop/folder_picker.dart';
import 'package:download_app/settings_manager.dart';
import 'package:download_app/utils/format_util.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' show GlassBackdropGroup;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final settings = SettingsManager.instance;
  late Directory tmp, downloads, parent, child, sibling;
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const provider = MethodChannel('plugins.flutter.io/path_provider');
  const storage = MethodChannel('leopard/storage');
  late String picked;
  final opened = <(String, String)>[];
  bool missingFile = false;
  final support = <String, bool?>{};
  final trashAttempts = <String>[];
  final recyclable = <String>{};
  Future<void> unmanaged(List<String> paths, Future<void> Function(Set<String>) run) => run({});
  setUp(() {
    support.clear();
    trashAttempts.clear();
    recyclable.clear();
  });
  setUpAll(() async {
    tmp = Directory(await (await Directory.systemTemp.createTemp('browser-')).resolveSymbolicLinks());
    downloads = await tmp.createTemp('downloads-');
    parent = await tmp.createTemp('other-');
    child = await Directory('${parent.path}/child').create();
    sibling = await Directory('${parent.path}-more').create();
    await File('${child.path}/inside.txt').writeAsString('inside');
    await File('${parent.path}/a.txt').writeAsString('longer');
    await File('${parent.path}/z.txt').writeAsString('z');
    messenger.setMockMethodCallHandler(provider, (_) async => downloads.path);
    messenger.setMockMethodCallHandler(storage, (call) async {
      if (call.method == 'canTrash') {
        final path = call.arguments as String;
        return support.containsKey(path) ? support[path] : true;
      }
      if (call.method == 'moveToTrash') {
        final path = call.arguments as String;
        trashAttempts.add(path);
        if (recyclable.contains(path)) {
          await File(path).rename('$path.recycled');
          return true;
        }
        throw PlatformException(code: 'trash', message: '回收站不可用');
      }
      if (call.method == 'openFile' || call.method == 'openFolder') {
        if (missingFile) throw PlatformException(code: 'path_access', message: '文件或目录不存在，请刷新列表');
        opened.add((call.method, call.arguments as String));
        return true;
      }
      if (call.method == 'restoreFolder' && Platform.isWindows) return call.arguments;
      final path = call.method == 'restoreFolder' ? call.arguments : picked;
      return {'path': path, 'bookmark': path};
    });
    SharedPreferences.setMockInitialValues({});
    await settings.initialize();
  });
  tearDownAll(() async {
    messenger.setMockMethodCallHandler(provider, null);
    messenger.setMockMethodCallHandler(storage, null);
    await tmp.delete(recursive: true);
  });

  test('同级前缀不合并，父目录覆盖子目录，重启恢复选择并清理失效路径', () async {
    Future<void> pick(Directory dir) async {
      picked = dir.path;
      expect(await settings.pickBrowserRoot(), isTrue);
    }

    await pick(child);
    await pick(sibling);
    await pick(parent);
    expect(settings.browserPaths, [downloads.path, sibling.path, parent.path]);
    await pick(parent);
    await pick(sibling);
    await pick(child);
    expect(settings.browserPath, parent.path);
    expect(settings.browserPaths, hasLength(3));
    expect(settings.effectiveDownloadPath, downloads.path);
    await settings.refreshBrowserRoots(select: downloads.path);
    expect(settings.browserPath, downloads.path);
    await settings.refreshBrowserRoots(select: parent.path);
    expect(settings.browserPath, parent.path);
    await sibling.delete();
    await settings.initialize();
    expect(settings.browserPaths, [downloads.path, parent.path]);
    expect(settings.browserPath, parent.path);
    final prefs = await SharedPreferences.getInstance();
    final data = jsonDecode(prefs.getString('desktop_browser_folders')!);
    expect(data['roots'], hasLength(1));
  }, skip: !Platform.isMacOS && !Platform.isWindows);

  test('加载、刷新与排序维持树形层级，收起丢弃子项，切换阻止旧读取回填', () async {
    final tree = BrowserTree();
    addTearDown(tree.dispose);
    List<String> names() => tree.rows.map((node) => node.file.name).toList();
    await File('${parent.path}/a.txt').setLastModified(DateTime(2020));
    await File('${parent.path}/z.txt').setLastModified(DateTime(2021));
    await tree.open(parent.path);
    expect(names(), ['child', 'z.txt', 'a.txt']);
    tree.toggleSort(TaskSortMode.addedTime);
    expect(names(), ['child', 'a.txt', 'z.txt']);
    await tree.toggle(tree.rows.first);
    expect(names(), ['child', 'inside.txt', 'a.txt', 'z.txt']);
    expect(tree.rows[1].depth, 1);
    tree.toggleSort(TaskSortMode.size);
    expect(names(), ['a.txt', 'z.txt', 'child', 'inside.txt']);
    tree.toggleSort(TaskSortMode.size);
    expect(names(), ['child', 'inside.txt', 'z.txt', 'a.txt']);
    tree.search('INSIDE');
    expect(names(), ['child', 'inside.txt']);
    tree.search('');
    await tree.open(parent.path, refresh: true);
    expect(names(), ['child', 'inside.txt', 'z.txt', 'a.txt']);
    final folder = tree.rows.first;
    await tree.toggle(folder);
    expect(folder.expanded, isFalse);
    final pending = tree.toggle(folder);
    await tree.toggle(folder);
    await pending;
    expect(names(), ['child', 'z.txt', 'a.txt']);
    final old = tree.toggle(folder);
    await tree.open(downloads.path);
    await old;
    expect(tree.rows, isEmpty);
  });

  test('全选只包括匹配项，收起清理子项，删除父子项时保留未选择的文件', () async {
    final dir = await tmp.createTemp('delete-');
    final sub = await Directory('${dir.path}/sub').create();
    await File('${sub.path}/photo.png').writeAsString('test');
    final keep = await File('${dir.path}/keep.txt').writeAsString('keep');
    final tree = BrowserTree();
    addTearDown(tree.dispose);
    await tree.open(dir.path);
    final folder = tree.rows.first;
    await tree.toggle(folder);
    tree.search('photo');
    tree.selectAll(true);
    expect(tree.selection.single.name, 'photo.png');
    tree.search('');
    expect(tree.checkAll, isNull);
    await tree.toggle(folder);
    expect(tree.selectionCount, 0);
    await tree.toggle(folder);
    tree.select(tree.rows[1]);
    tree.select(folder);
    expect(tree.selectionCount, 2);
    final targets = deletionTargets(tree.selection);
    expect(targets, hasLength(1));
    support[sub.path] = false;
    expect(
      await deleteBrowserFiles(
        dir.path,
        targets,
        resolvedRoot: tree.resolvedRoot!,
        guard: unmanaged,
        permanent: await permanentDeletePaths(targets),
      ),
      isEmpty,
    );
    expect(trashAttempts, isEmpty);
    expect(await sub.exists(), isFalse);
    expect(await keep.exists(), isTrue);
    await tree.open(dir.path, refresh: true);
    expect(tree.selectionCount, 0);
    expect(tree.rows.single.file.name, 'keep.txt');
  });

  test('回收成功后文件仍可恢复，不再执行永久删除', () async {
    final dir = await tmp.createTemp('recycle-');
    final item = await File('${dir.path}/sample.txt').writeAsString('sample');
    recyclable.add(item.path);
    final tree = BrowserTree();
    addTearDown(tree.dispose);
    await tree.open(dir.path);
    tree.selectAll(true);
    expect(await permanentDeletePaths(tree.selection), isEmpty);
    expect(
      await deleteBrowserFiles(dir.path, tree.selection, resolvedRoot: tree.resolvedRoot!, guard: unmanaged),
      isEmpty,
    );
    expect(trashAttempts, [item.path]);
    expect(await File('${item.path}.recycled').readAsString(), 'sample');
  });

  test('混合选择仅永久删除明确不支持回收的文件，回收失败不降级', () async {
    final dir = await tmp.createTemp('mixed-');
    final files = [
      for (final name in ['supported', 'unknown', 'unsupported']) File('${dir.path}/$name'),
    ];
    for (final file in files) {
      await file.writeAsString('test');
    }
    support[files[1].path] = null;
    support[files[2].path] = false;
    final tree = BrowserTree();
    addTearDown(tree.dispose);
    await tree.open(dir.path);
    tree.selectAll(true);
    final permanent = await permanentDeletePaths(tree.selection);
    expect(permanent, {files[2].path});
    final errors = await deleteBrowserFiles(
      dir.path,
      tree.selection,
      resolvedRoot: tree.resolvedRoot!,
      guard: unmanaged,
      permanent: permanent,
    );
    expect(errors, hasLength(2));
    expect(trashAttempts, unorderedEquals([files[0].path, files[1].path]));
    expect(files.map((file) => file.existsSync()), [true, true, false]);
  });

  test('沙盒 Downloads 入口允许回收子目录文件，链接改指后阻止删除', () async {
    final dir = await tmp.createTemp('sandbox-');
    final folder = await Directory('${dir.path}/真实下载/文件svg').create(recursive: true);
    final file = await File('${folder.path}/链接.svg').writeAsString('svg');
    final link = await Link('${dir.path}/Downloads').create('真实下载');
    final tree = BrowserTree();
    addTearDown(tree.dispose);
    await tree.open(link.path);
    await tree.toggle(tree.rows.first);
    tree.select(tree.rows.last);
    recyclable.add(file.path);
    expect(
      await deleteBrowserFiles(link.path, tree.selection, resolvedRoot: tree.resolvedRoot!, guard: unmanaged),
      isEmpty,
    );
    expect(trashAttempts, [file.path]);
    expect(await File('${file.path}.recycled').readAsString(), 'svg');

    final other = await Directory('${dir.path}/其他/文件svg').create(recursive: true);
    final untouched = await File('${other.path}/链接.svg').writeAsString('keep');
    await link.update('其他');
    expect(
      await deleteBrowserFiles(
        link.path,
        tree.selection,
        resolvedRoot: tree.resolvedRoot!,
        guard: unmanaged,
        permanent: {tree.selection.single.fullPath},
      ),
      hasLength(1),
    );
    expect(await untouched.readAsString(), 'keep');
  }, skip: Platform.isWindows);

  test('目录被链接替换后不会删除链接外的文件', () async {
    final dir = await tmp.createTemp('safe-');
    final sub = await Directory('${dir.path}/sub').create();
    final file = await File('${sub.path}/keep.txt').writeAsString('keep');
    final tree = BrowserTree();
    addTearDown(tree.dispose);
    await tree.open(dir.path);
    await tree.toggle(tree.rows.first);
    tree.select(tree.rows[1]);
    final moved = await sub.rename('${dir.path}-moved');
    await Link(sub.path).create(moved.path);
    expect(
      await deleteBrowserFiles(dir.path, tree.selection, resolvedRoot: tree.resolvedRoot!, guard: unmanaged),
      hasLength(1),
    );
    expect(await file.readAsString(), 'keep');
  }, skip: Platform.isWindows);

  testWidgets('悬停文件时大小切换为打开图标，点击交给系统，移出恢复大小', (tester) async {
    final directory = await tester.runAsync(() async {
      final dir = await tmp.createTemp('hover-');
      await Directory('${dir.path}/folder').create();
      await File('${dir.path}/示例 1.png').writeAsString('test');
      return dir;
    });
    await tester.pumpWidget(const CupertinoApp(home: DesktopFileBrowser()));
    final tree = tester
        .widgetList<ListenableBuilder>(find.byType(ListenableBuilder))
        .map((b) => b.listenable)
        .whereType<BrowserTree>()
        .first;
    await tester.runAsync(() => tree.open(directory!.path));
    await tester.pumpAndSettle();
    await tester.tap(find.text('示例 1.png'));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopFileBrowser), findsOneWidget);
    expect(find.byType(PageView), findsNothing);
    expect(opened, isEmpty);
    final size = find.text(FormatUtil.size(4));
    final icon = find.byIcon(CupertinoIcons.folder);
    expect(size, findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(find.text('示例 1.png')));
    await tester.pumpAndSettle();
    expect(icon, findsOneWidget);
    expect(size, findsNothing);
    if (!Platform.isLinux) {
      await mouse.moveTo(tester.getCenter(icon));
      await tester.pumpAndSettle();
      await mouse.down(tester.getCenter(icon));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(opened, [('openFile', tree.rows.last.file.fullPath)]);
      expect(tree.selectionCount, 0);
    }
    await mouse.moveTo(tester.getCenter(find.text('folder')));
    await tester.pumpAndSettle();
    expect(icon, findsOneWidget);
    expect(size, findsOneWidget);
    if (!Platform.isLinux) {
      await mouse.moveTo(tester.getCenter(icon));
      await tester.pumpAndSettle();
      await mouse.down(tester.getCenter(icon));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(opened.last, ('openFolder', tree.rows.first.file.fullPath));
      expect(tree.rows.first.expanded, isFalse);
    }
    await mouse.moveTo(tester.getCenter(find.text('刷新')));
    await tester.pumpAndSettle();
    expect(icon, findsNothing);
    await mouse.removePointer();
  });

  testWidgets('PNG 打开失败展示原生错误和错误图标', (tester) async {
    missingFile = true;
    addTearDown(() => missingFile = false);
    await tester.pumpWidget(
      CupertinoApp(
        home: Builder(
          builder: (context) =>
              DesktopOpenAction(isDirectory: false, resolvePath: () => '${parent.path}/示例 1.png').button(context),
        ),
      ),
    );
    await tester.tap(find.byIcon(CupertinoIcons.folder));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('文件或目录不存在，请刷新列表'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.xmark_circle_fill), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.check_mark_circled_solid), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  }, skip: Platform.isLinux);

  testWidgets('行内删除只确认当前项，取消后保留文件和勾选', (tester) async {
    await tester.pumpWidget(const CupertinoApp(home: DesktopFileBrowser()));
    final tree = tester
        .widgetList<ListenableBuilder>(find.byType(ListenableBuilder))
        .map((b) => b.listenable)
        .whereType<BrowserTree>()
        .first;
    await tester.runAsync(() => tree.open(parent.path));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CupertinoCheckbox).first);
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(find.text('a.txt')));
    await tester.pumpAndSettle();
    expect(find.byIcon(CupertinoIcons.folder), findsOneWidget);
    final trash = find.byWidgetPredicate((w) => w is DesktopActionButton && w.label == '删除文件');
    await tester.tap(trash);
    await tester.pumpAndSettle();
    expect(find.text('删除文件'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    expect(find.text('将永久删除，无法恢复'), findsNothing);
    expect(find.textContaining('a.txt', findRichText: true), findsWidgets);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(tree.selectionCount, 3);
    expect(File('${parent.path}/a.txt').existsSync(), isTrue);
    await mouse.removePointer();
  });

  testWidgets('选择时保留搜索和刷新，隐藏目录操作，取消删除保留勾选', (tester) async {
    await tester.binding.setSurfaceSize(const Size(512, 460));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const CupertinoApp(home: DesktopFileBrowser()));
    final tree = tester
        .widgetList<ListenableBuilder>(find.byType(ListenableBuilder))
        .map((b) => b.listenable)
        .whereType<BrowserTree>()
        .first;
    await tester.runAsync(() => tree.open(parent.path));
    await tester.pumpAndSettle();
    final boxes = find.byType(CupertinoCheckbox);
    expect(boxes, findsNWidgets(4));
    final picker = find
        .ancestor(of: find.byIcon(CupertinoIcons.chevron_down), matching: find.byType(CupertinoButton))
        .first;
    final narrow = tester.getSize(picker).width;
    await tester.binding.setSurfaceSize(const Size(1100, 460));
    await tester.pumpAndSettle();
    expect(tester.getSize(picker).width, greaterThan(narrow + 400));
    await tester.binding.setSurfaceSize(const Size(512, 460));
    await tester.pumpAndSettle();
    await tester.tap(boxes.at(1));
    await tester.pumpAndSettle();
    expect(find.text('删除 1 项'), findsOneWidget);
    expect(find.text('打开目录'), findsNothing);
    expect(find.byIcon(CupertinoIcons.chevron_down), findsNothing);
    expect(find.text('刷新'), findsOneWidget);
    final group = GlassBackdropGroup.keyOf(tester.element(find.text('刷新')));
    expect(group, isNotNull);
    expect(GlassBackdropGroup.keyOf(tester.element(find.text('取消选择'))), same(group));
    expect(find.text('搜索文件'), findsOneWidget);
    expect(tester.widget<CupertinoCheckbox>(boxes.first).value, isNull);
    await tester.tap(boxes.first);
    await tester.pumpAndSettle();
    support['${parent.path}/a.txt'] = false;
    await tester.tap(find.text('删除 3 项'));
    await tester.pumpAndSettle();
    expect(find.text('删除文件'), findsOneWidget);
    expect(find.text('删除 3 项'), findsWidgets);
    expect(find.text('将永久删除，无法恢复'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(tree.selectionCount, 3);
    await tester.tap(find.text('取消选择'));
    await tester.pumpAndSettle();
    expect(find.text('打开目录'), findsOneWidget);
    expect(tree.selectionCount, 0);
  });

  for (final brightness in Brightness.values) {
    testWidgets('目录栏在 $brightness 下优先保留当前目录并支持同名路径切换', (tester) async {
      const first = '/Users/demo/工作/资料';
      const second = '/Users/demo/个人/资料';
      String? selection;
      Widget picker(double width) => CupertinoApp(
        theme: CupertinoThemeData(brightness: brightness),
        home: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: width,
            child: DesktopFolderPicker(
              current: first,
              paths: const [first, second],
              enabled: true,
              onPick: () {},
              onSelect: (value) => selection = value,
            ),
          ),
        ),
      );
      await tester.pumpWidget(picker(132));
      await tester.pumpAndSettle();
      expect(find.text('资料'), findsOneWidget);
      expect(find.text('工作'), findsNothing);
      await tester.pumpWidget(picker(520));
      await tester.pumpAndSettle();
      expect(find.text('工作'), findsOneWidget);
      expect(find.text('资料'), findsOneWidget);
      await tester.tap(find.text('资料'));
      await tester.pumpAndSettle();
      expect(find.text(first), findsOneWidget);
      expect(find.text(second), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.check_mark), findsOneWidget);
      await tester.tap(find.text(second));
      await tester.pumpAndSettle();
      expect(selection, second);
      expect(find.text(second), findsNothing);
    });
  }

  testWidgets('窄窗口支持路径菜单、列头悬停和互斥排序', (tester) async {
    Future<void> animate() async {
      for (var i = 0; i < 24; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    await tester.binding.setSurfaceSize(const Size(512, 460));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const CupertinoApp(home: DesktopFileBrowser()));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('打开目录'), findsOneWidget);
    expect(find.text('刷新'), findsOneWidget);
    expect(find.textContaining('排序'), findsNothing);
    void check(String label, bool ascending) {
      final icon = find.byIcon(ascending ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down);
      expect(icon, findsOneWidget);
      expect(find.byIcon(ascending ? CupertinoIcons.arrow_down : CupertinoIcons.arrow_up), findsNothing);
      expect(find.descendant(of: find.widgetWithText(CupertinoButton, label), matching: icon), findsOneWidget);
    }

    check('修改时间', false);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(find.text('名称')));
    await tester.pump();
    final box = find
        .ancestor(of: find.widgetWithText(CupertinoButton, '名称'), matching: find.byType(DecoratedBox))
        .first;
    BoxDecoration decoration() => tester.widget<DecoratedBox>(box).decoration as BoxDecoration;
    expect(decoration().boxShadow, isNotEmpty);
    await mouse.removePointer();
    await tester.pump();
    expect(decoration().boxShadow, isNull);
    for (final (label, asc) in [
      ('修改时间', true),
      ('名称', false),
      ('名称', true),
      ('名称', false),
      ('大小', false),
      ('大小', true),
      ('修改时间', false),
    ]) {
      await tester.tap(find.text(label));
      await animate();
      check(label, asc);
    }
    await tester.tap(find.byIcon(CupertinoIcons.chevron_down).first);
    await animate();
    expect(find.text(settings.browserPath!), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });
}
