import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/delete_tasks_dialog.dart';
import 'package:download_app/pages/desktop/delete_tasks_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final desktop in [true, false]) {
    testWidgets('${desktop ? '桌面端' : '移动端'} 移除任务默认保留文件，清理范围须明确确认', (tester) async {
      await tester.pumpWidget(const CupertinoApp(home: Center(child: Text('demo'))));
      final context = tester.element(find.text('demo'));
      final confirm = desktop ? confirmDesktopTaskDeletion : confirmTaskDeletion;
      final warning = find.textContaining('已取消勾选的文件和 .parts 文件');
      final keep = confirm(context, 1);
      await tester.pumpAndSettle();
      expect(warning, findsNothing);
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(await keep, isFalse);

      final purge = confirm(context, 1);
      await tester.pumpAndSettle();
      await tester.tap(find.text('同时删除文件'));
      await tester.pumpAndSettle();
      expect(warning, findsOneWidget);
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(await purge, isTrue);

      final cancel = confirm(context, 2);
      await tester.pumpAndSettle();
      await tester.tap(find.text('同时删除文件'));
      await tester.pumpAndSettle();
      expect(find.textContaining('任务仍会移除'), findsOneWidget);
      await tester.tap(find.text('同时删除文件'));
      await tester.pumpAndSettle();
      expect(warning, findsNothing);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(await cancel, isNull);
    });
  }
}
