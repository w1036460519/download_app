import 'dart:async';
import 'dart:typed_data';

import 'package:download_app/components/add_task.dart';
import 'package:download_app/components/add_task_header.dart';
import 'package:download_app/components/add_torrent_task.dart';
import 'package:download_app/engine/download_task_handler.dart';
import 'package:download_app/engine/models/task_file.dart';
import 'package:file_selector/file_selector.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/add_task_popup.dart';
import 'package:download_app/components/app_splash.dart';
import 'package:download_app/download_compact_page.dart';
import 'package:download_app/download_detail_page.dart';
import 'package:download_app/download_task.dart';
import 'package:download_app/pages/home_compact_page.dart';
import 'package:download_app/task_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

class _SlowParser extends Fake implements DownloadTaskHandler {
  final done = Completer<void>();
  bool started = false;
  @override
  Future<({List<int>? bytes, String fileFingerprint, String name, List<TaskFile> files})?> prepareTorrentFile(
    String path,
  ) async {
    started = true;
    await done.future;
    return (
      bytes: null,
      fileFingerprint: 'demo',
      name: 'demo',
      files: const [TaskFile(fileIndex: 0, name: 'a.jpg', path: 'a.jpg', totalSize: 5)],
    );
  }
}

void main() {
  testWidgets('解析中关闭添加窗口，退出动画期间返回的结果不会打开详情', (tester) async {
    final parser = _SlowParser();
    await tester.pumpWidget(
      CupertinoApp(
        home: Builder(
          builder: (context) => CupertinoButton(
            onPressed: () => showCupertinoDialog<void>(
              context: context,
              builder: (_) => SafeArea(
                child: Column(
                  children: [
                    const AddTaskHeader(),
                    Expanded(
                      child: AddTask(
                        handler: parser,
                        pickTorrent: () async =>
                            XFile.fromData(Uint8List(5), name: 'demo.torrent', path: '/demo.torrent'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            child: const Text('打开'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文件').hitTestable().first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择文件'));
    await tester.pump();
    expect(parser.started, isTrue);
    await tester.tap(find.byIcon(CupertinoIcons.xmark).hitTestable());
    await tester.pump();
    parser.done.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AddTask), findsNothing);
    expect(find.byType(AddTorrentTask), findsNothing);
    expect(find.text('打开').hitTestable(), findsOneWidget);
  });

  testWidgets('开屏覆盖固定导航按钮，淡出后保留任务页，三个标签页标题对齐', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CupertinoApp(
        builder: (_, child) => AppSplash(
          isDesktop: false,
          ready: true,
          page: GlassNavigationShell(enableBackButtonHistoryMenu: false, child: child!),
        ),
        home: const HomeCompactPage(),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(AppSplash.duration ~/ 2);
    expect(find.byType(GlassNavigationShell, skipOffstage: false), findsNothing);
    expect(find.byType(DownloadCompactPage, skipOffstage: false), findsNothing);
    await tester.pump(AppSplash.duration ~/ 2 + const Duration(milliseconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byKey(const ValueKey('splash-overlay')), findsOneWidget);
    final tasks = tester.element(find.byType(DownloadCompactPage));
    final search = find.byIcon(CupertinoIcons.search).hitTestable();
    expect(search, findsNothing);
    expect(find.byIcon(CupertinoIcons.gear).hitTestable(), findsNothing);
    await tester.pumpAndSettle();
    expect(tester.element(find.byType(DownloadCompactPage)), same(tasks));
    expect(search, findsOneWidget);
    final summary = tester.element(find.textContaining('暂无传输任务'));
    expect(InheritedGlassSurfaceStyle.maybeOf(summary), GlassSurfaceStyle.glass);

    Finder header(String title) => find.descendant(of: find.byType(GlassAppBar), matching: find.text(title));
    final target = tester.getTopLeft(header('下载'));
    for (final (icon, title) in [(CupertinoIcons.folder, '文件'), (CupertinoIcons.gear, '设置')]) {
      await tester.tap(find.byIcon(icon).hitTestable());
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(header(title)), target);
    }
  });

  testWidgets('任务列表切换标签后恢复滚动位置，导航栏只绑定当前列表', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (var i = 0; i < 15; i++) {
      final key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'https://example.com/$i');
      TaskManager.instance.addTask(DownloadTask(key: key, savePath: '', rootName: '$i.zip'));
      addTearDown(() => TaskManager.instance.removeTask(key));
    }
    await tester.pumpWidget(const CupertinoApp(home: HomeCompactPage()));
    await tester.pumpAndSettle();
    ScrollController controller() {
      final list = tester.widget<CustomScrollView>(find.byKey(const PageStorageKey('download-tasks')));
      expect(tester.widget<GlassAppBar>(find.byType(GlassAppBar)).scrollController, same(list.controller));
      return list.controller!;
    }

    controller().jumpTo(100);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.gear).hitTestable());
    await tester.pumpAndSettle();
    final tasksTab = find.descendant(
      of: find.byType(GlassTabBar),
      matching: find.byIcon(CupertinoIcons.arrow_down_circle),
    );
    await tester.tap(tasksTab.hitTestable());
    await tester.pumpAndSettle();
    expect(controller().offset, closeTo(100, 0.1));
  });

  testWidgets('窄屏任务栏在搜索和多选之间切换，退出后可继续使用更多菜单', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'https://example.com/demo');
    TaskManager.instance.addTask(DownloadTask(key: key, savePath: '', rootName: 'demo.zip'));
    addTearDown(() => TaskManager.instance.removeTask(key));
    await tester.pumpWidget(
      CupertinoApp(
        builder: (_, child) => GlassNavigationShell(enableBackButtonHistoryMenu: false, child: child!),
        home: const DownloadCompactPage(),
      ),
    );
    await tester.pumpAndSettle();
    final scroll = tester.widget<GlassAppBar>(find.byType(GlassAppBar)).scrollController;
    expect(scroll, isNotNull);
    await tester.tap(find.byIcon(CupertinoIcons.search).hitTestable());
    await tester.pumpAndSettle();
    expect(tester.widget<GlassAppBar>(find.byType(GlassAppBar)).scrollController, same(scroll));
    final search = find.byType(GlassSearchBar);
    await tester.enterText(search, 'demo');
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(GlassListTile));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 项'), findsOneWidget);
    await tester.tap(find.byIcon(CupertinoIcons.xmark).hitTestable());
    await tester.pumpAndSettle();
    expect(tester.widget<GlassSearchBar>(search).controller!.text, 'demo');
    await tester.tap(find.byIcon(CupertinoIcons.xmark).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.ellipsis).hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('全部暂停'), findsOneWidget);
    await tester.tap(find.text('选择'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全选').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('已选 1 项'), findsOneWidget);
  });

  testWidgets('任务详情保留玻璃卡片，可切换文件和详情', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const key = TaskKey(clientId: 'test', keyType: kKeyTypeLocal, naturalKey: 'detail');
    final task = DownloadTask(key: key, savePath: '/Downloads', rootName: 'demo.zip', totalSize: 100);
    addTearDown(task.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(CupertinoApp(navigatorKey: navigator, home: const SizedBox()));
    navigator.currentState!.push(CupertinoPageRoute<void>(builder: (_) => DownloadDetailPage(task: task)));
    await tester.pumpAndSettle();
    final details = find.byType(CustomScrollView);
    expect(details, findsOneWidget);
    final scroll = tester.widget<CustomScrollView>(details).controller!;
    GlassAppBar bar() => tester.widget<GlassAppBar>(find.byType(GlassAppBar));
    expect(bar().scrollController, same(scroll));
    expect(find.descendant(of: details, matching: find.byType(AdaptiveGlass)), findsWidgets);
    await tester.tap(find.text('文件').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.text('暂无文件'), findsOneWidget);
    expect(bar().scrollController, isNull);
    expect(scroll.hasClients, isFalse);
    await tester.tap(find.text('详情').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.text('保存路径'), findsOneWidget);
    expect(bar().scrollController, same(scroll));
    expect(scroll.hasClients, isTrue);
    await tester.tap(find.byIcon(CupertinoIcons.back).hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(DownloadDetailPage), findsNothing);
  });

  testWidgets('添加任务从底部展开，键盘出现时保留已输入的链接，关闭后回到原页', (tester) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      CupertinoApp(
        builder: (_, child) => GlassNavigationShell(enableBackButtonHistoryMenu: false, child: child!),
        home: Builder(
          builder: (context) => GlassScaffold(
            appBar: GlassAppBar.pinned(
              actions: [
                GlassBarItem.sheet(
                  icon: const Icon(CupertinoIcons.add),
                  onPresent: (anchor) => AddTaskPopup.show(context, anchor: anchor),
                ),
              ],
            ),
            body: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final add = find.byIcon(CupertinoIcons.add).hitTestable();
    await tester.tap(add);
    await tester.pumpAndSettle();
    final field = find.byType(EditableText);
    expect(
      InheritedGlassSurfaceStyle.maybeOf(tester.element(find.byType(AddTaskPopup))),
      isNot(GlassSurfaceStyle.solid),
    );
    final initialTop = tester.getTopLeft(find.byType(AddTaskPopup)).dy;
    await tester.enterText(field, 'https://example.com/demo.zip');
    tester.view.viewInsets = FakeViewPadding(bottom: 300 * tester.view.devicePixelRatio);
    await tester.pumpAndSettle();
    expect(find.text('已解析 1 个链接'), findsOneWidget);
    await tester.enterText(field, Uri.encodeComponent('https://example.org/demo.zip'));
    await tester.pumpAndSettle();
    expect(find.text('开始下载（1）'), findsOneWidget);
    await tester.enterText(field, 'ed2k://|file|sample.bin|26|D79E1C308AA5BBCDEEA8ED63DF412DA9|/');
    await tester.pumpAndSettle();
    expect(find.textContaining('ED2K 暂无来源'), findsOneWidget);
    expect(find.text('开始下载（1）'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(AddTaskPopup)).dy, lessThan(initialTop));
    expect(tester.getBottomLeft(field).dy, lessThanOrEqualTo(512));
    await tester.tap(find.byIcon(CupertinoIcons.xmark).hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(AddTaskPopup), findsNothing);
    expect(add, findsOneWidget);
  });
}
