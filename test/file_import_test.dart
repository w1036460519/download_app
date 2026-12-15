import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/file_import_card.dart';
import 'package:download_app/mobile/file_import.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('leopard/file_import');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final job = FileImport.instance;
  tearDown(() {
    job.dismiss();
    messenger.setMockMethodCallHandler(channel, null);
  });
  Future<void> progress({required int total, required int copied}) async {
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        MethodCall('progress', {
          'name': '例子.bin',
          'scanning': false,
          'completed': 1,
          'count': 2,
          'copied': copied,
          'total': total,
        }),
      ),
      (_) {},
    );
  }

  test('文件夹导入期间阻止重复操作，未知大小仅显示计数，完成后刷新', () async {
    final result = Completer<int>();
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      return result.future;
    });
    final pending = job.start('/downloads', folder: true);
    await job.start('/downloads', folder: false);
    expect(calls.single.arguments, {'destination': '/downloads', 'folder': true});
    expect(job.busy.value, isTrue);
    await progress(total: -1, copied: 60);
    expect(job.fraction, isNull);
    expect(job.copied, 60);
    await progress(total: 100, copied: 80);
    expect(job.fraction, 0.8);
    result.complete(2);
    await pending;
    expect(job.busy.value, isFalse);
    expect(job.message, '已导入 2 个文件');
  });

  test('取消会等到原生端回收资源，重复取消仅发送一次', () async {
    final result = Completer<int?>();
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'start') return result.future;
      return null;
    });
    final pending = job.start('/downloads', folder: false);
    await job.cancel();
    await job.cancel();
    expect(calls, ['start', 'cancel']);
    expect(job.busy.value, isTrue);
    result.complete(null);
    await pending;
    expect(job.busy.value, isFalse);
    expect(job.message, contains('已取消'));
  });

  test('失败可重试，选择器取消不显示错误', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => throw PlatformException(code: 'import', message: '存储空间不足'),
    );
    await job.start('/downloads', folder: false);
    expect(job.message, '存储空间不足');
    expect(job.busy.value, isFalse);
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    await job.start('/downloads', folder: true);
    expect(job.message, isNull);
    expect(job.busy.value, isFalse);
  });

  testWidgets('窄屏显示文件进度，取消后可关闭提示', (tester) async {
    final result = Completer<int?>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'start') return result.future;
      result.complete(null);
      return null;
    });
    await tester.pumpWidget(
      const CupertinoApp(
        home: Center(child: SizedBox(width: 280, child: FileImportCard())),
      ),
    );
    final pending = job.start('/downloads', folder: false);
    await tester.pump();
    expect(find.byType(CupertinoActivityIndicator), findsOneWidget);
    await progress(total: 100, copied: 80);
    await tester.pump();
    expect(find.byType(CupertinoActivityIndicator), findsNothing);
    expect(tester.widget<CupertinoLinearActivityIndicator>(find.byType(CupertinoLinearActivityIndicator)).progress, .8);
    expect(find.text('例子.bin'), findsOneWidget);
    expect(find.text('80.0%'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pump();
    await pending;
    await tester.pump();
    expect(find.textContaining('已取消'), findsOneWidget);
    job.dismiss();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
