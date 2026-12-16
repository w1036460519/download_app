import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/file_operations.dart';
import 'package:download_app/task_status.dart';
import 'package:download_app/utils/app_colors.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color foreground, Color background) {
  final a = foreground.computeLuminance() + .05;
  final b = background.computeLuminance() + .05;
  return a > b ? a / b : b / a;
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('$brightness 的文字色与实底有足够对比度，任务状态与传输曲线分开取色', (tester) async {
      await tester.pumpWidget(
        CupertinoApp(
          theme: CupertinoThemeData(brightness: brightness, primaryColor: AppColors.primary),
          home: const SizedBox(key: ValueKey('page')),
        ),
      );
      final context = tester.element(find.byKey(const ValueKey('page')));
      final colors = AppColors(context);
      expect(colors.destructive, CupertinoColors.systemRed.resolveFrom(context));
      expect(colors.destructive, isNot(colors.error));
      for (final bg in [colors.page, colors.panel, colors.surface, colors.elevatedSurface]) {
        for (final fg in [
          colors.label,
          colors.secondary,
          colors.actionLabel,
          colors.error,
          colors.warning,
          colors.success,
        ]) {
          expect(contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: '$fg on $bg');
        }
      }
      expect(colors.taskStatusColor(TaskStatus.completed), colors.success);
      expect(colors.progressColor(TaskStatus.completed), colors.success);
      expect(colors.taskStatusColor(TaskStatus.downloading, text: true), colors.actionLabel);
      expect(colors.progressColor(TaskStatus.paused), colors.disabled);
      for (final status in [TaskStatus.fail, TaskStatus.error, TaskStatus.invalidated]) {
        expect(colors.taskStatusColor(status), colors.error);
      }
      expect(colors.downloadData, colors.action);
      expect(colors.uploadData, isNot(colors.success));
      expect(FileCategory.image.color(colors), colors.fileIconColor('image'));
      expect(FileCategory.video.color(colors), colors.fileIconColor('video'));
      expect(FileCategory.other.color(colors), colors.fileIconColor('unknown'));
    });
  }
}
