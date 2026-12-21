import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('任务状态与 Rust Status::code 一致，删除中保留编号 8', () {
    expect(TaskStatus.values.map((s) => s.value), [0, 1, 2, 3, 4, 5, 8]);
    for (final status in TaskStatus.values) {
      expect(TaskStatus.fromValue(status.value), status);
    }
    expect(TaskStatus.values.where((s) => s.canResume), [TaskStatus.paused, TaskStatus.error]);
  });

  test('未知状态不能变成允许继续的失败任务', () {
    for (final code in [-1, 6, 7, 9, 99]) {
      expect(() => TaskStatus.fromValue(code), throwsFormatException);
    }
  });

  test('Rust 业务码和 Flutter 本地连接错误码分开处理', () {
    expect(DwReason.values.map((e) => e.value), [0, 1, 2, 3, 4, 5]);
    for (final reason in DwReason.values) {
      expect(DwReason.fromValue(reason.value), reason);
    }
    expect(() => DwReason.fromValue(6), throwsFormatException);
  });
}
