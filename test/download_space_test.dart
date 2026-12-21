import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/add_task.dart';
import 'package:download_app/download_compact_page.dart';
import 'package:download_app/download_space.dart';
import 'package:download_app/engine/download_task_handler.dart';
import 'package:download_app/pages/desktop/add_link_dialog.dart';
import 'package:download_app/pages/desktop/name_tooltip.dart';
import 'package:download_app/settings_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' show GlassTextArea;

class _Handler extends Fake implements DownloadTaskHandler {
  @override
  Future<Set<String>> addLinkTasks(List<String> links, {String? savePath}) async =>
      links.where((link) => !link.endsWith('/bad')).toSet();
}

void main() {
  const disk = MethodChannel('leopard/disk_space');
  const paths = MethodChannel('plugins.flutter.io/path_provider');

  testWidgets('任务页只显示会话中的容量，定时汇总速度和切换标签都不查磁盘', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final requests = <String>[];
    messenger.setMockMethodCallHandler(disk, (call) async {
      expect(call.method, 'availableBytes');
      requests.add(call.arguments as String);
      return requests.length * 1024;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(disk, null));
    const home = CupertinoApp(home: DownloadCompactPage(desktop: true));
    await DownloadSpace.refresh('/default');
    await tester.pumpWidget(home);
    expect(find.text('可用 1.0 KB'), findsOneWidget);
    await tester.pump(const Duration(seconds: 90));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(home);
    expect(requests, ['/default']);
    await DownloadSpace.refresh('/other');
    await tester.pump();
    expect(find.text('可用 2.0 KB'), findsOneWidget);
    expect(
      tester
          .widgetList<DesktopNameTooltip>(find.byType(DesktopNameTooltip))
          .any((tip) => tip.message.contains('/other')),
      isTrue,
    );
    expect(requests, ['/default', '/other']);
  });

  testWidgets('预览目录不改变任务栏，同一目录和不同目录的旧请求都不能覆盖新容量', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final slow = Completer<int>();
    var calls = 0;
    messenger.setMockMethodCallHandler(disk, (call) async {
      calls++;
      if (calls <= 2) return slow.future;
      return calls * 1024;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(disk, null));
    final first = DownloadSpace.refresh('/startup');
    final second = DownloadSpace.refresh('/other');
    await DownloadSpace.refresh('/other');
    expect(await DownloadSpace.read('/preview'), 4096);
    slow.complete(1024);
    await Future.wait([first, second]);
    expect(DownloadSpace.current.value, (directory: '/other', bytes: 3072));
  });

  testWidgets('目标盘不可用时不沿用上一次容量', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(disk, (call) async => 1024);
    addTearDown(() => messenger.setMockMethodCallHandler(disk, null));
    await DownloadSpace.refresh('/target');
    expect(DownloadSpace.current.value.bytes, 1024);
    messenger.setMockMethodCallHandler(disk, (call) async => throw PlatformException(code: 'offline'));
    await DownloadSpace.refresh('/target');
    expect(DownloadSpace.current.value.bytes, isNull);
  });

  testWidgets('桌面和手机提交一批链接，部分成功只刷新一次，重试失败不刷新', (tester) async {
    final dir = await tester.runAsync(() => Directory.systemTemp.createTemp('download-space-'));
    addTearDown(() => dir!.delete(recursive: true));
    final messenger = tester.binding.defaultBinaryMessenger;
    final requests = <String>[];
    messenger.setMockMethodCallHandler(paths, (_) async => dir!.path);
    messenger.setMockMethodCallHandler(disk, (call) async {
      requests.add(call.arguments as String);
      return 1024;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      messenger.setMockMethodCallHandler(disk, null);
    });
    final directory = await tester.runAsync(SettingsManager.instance.resolveDownloadPath);
    const links = 'https://example.com/a\nhttps://example.com/b\nhttps://example.com/bad';
    await tester.pumpWidget(CupertinoApp(home: DesktopLinkDialog(handler: _Handler())));
    await tester.enterText(find.byType(GlassTextArea), links);
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加 3 个任务'));
    await tester.pumpAndSettle();
    expect(requests, [directory]);
    await tester.tap(find.text('添加 1 个任务'));
    await tester.pumpAndSettle();
    expect(requests, [directory]);

    requests.clear();
    await tester.pumpWidget(CupertinoApp(home: AddTask(handler: _Handler())));
    await tester.enterText(find.byType(EditableText), links);
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始下载（3）'));
    await tester.pumpAndSettle();
    expect(requests, [directory]);
    await tester.tap(find.text('开始下载（1）'));
    await tester.pumpAndSettle();
    expect(requests, [directory]);
  });
}
