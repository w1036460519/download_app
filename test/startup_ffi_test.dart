import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:download_app/download_task.dart';
import 'package:download_app/engine/download_task_handler.dart';
import 'package:download_app/engine/download_wrapper_binding.dart';
import 'package:download_app/task_manager.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('启动任务按时间倒序去重，回放变化只通知列表一次', () async {
    final manager = TaskManager.instance;
    DownloadTask task(int id) => DownloadTask(
      key: TaskKey(clientId: 'demo', keyType: kKeyTypeHttp, naturalKey: 'task-$id'),
      savePath: '/tmp',
      createTime: DateTime.fromMillisecondsSinceEpoch(id),
    );
    final first = task(1);
    final second = task(2);
    final prepared = TaskManager.prepare([first, second, task(2)]);
    expect(prepared.keys, [second.key, first.key]);
    var updates = 0;
    void observe() => updates++;
    manager.addListener(observe);
    addTearDown(() {
      manager.removeListener(observe);
      manager.clearTasks();
    });
    manager.install(
      prepared,
      replay: () {
        manager.removeTask(first.key!);
        manager[second.key!]!.taskStatus = TaskStatus.paused;
        manager.addTask(task(3));
      },
    );
    expect(updates, 1);
    expect(manager.tasks.map((t) => t.key), [task(3).key, second.key]);
    manager[second.key!]!.taskStatus = TaskStatus.queued;
    expect(updates, 2);
  });

  test('异步初始化与快照恢复期间保留网络策略和主 isolate 的任务回调', () async {
    final dir = await Directory.systemTemp.createTemp('startup-ffi-');
    const client = 'startup-test';
    const url = 'https://example.invalid/startup.zip';
    const key = TaskKey(clientId: client, keyType: kKeyTypeHttp, naturalKey: url);
    final handler = DownloadTaskHandler.instance;
    handler.initialize();
    try {
      if (Platform.isWindows) {
        // flutter test 使用 flutter_tester.exe，不要求它加载桌面端的 flutter_windows.dll。
        final arch = Abi.current() == Abi.windowsArm64 ? 'arm64' : 'x64';
        final runtime = DownloadWrapperBinding.runtime;
        expect(runtime, contains('exe=$arch '));
        expect(runtime, contains('rust=$arch'));
        expect(runtime, contains('rustAbi=8 '));
      }
      expect(DownloadWrapperBinding.setNetworkPolicy(networkType: 0, allowMobileData: false), 0);
      final startup = DownloadWrapperBinding.setConfig(clientId: client, documentPath: dir.path);
      expect(DownloadWrapperBinding.setNetworkPolicy(networkType: 2, allowMobileData: false), 0);
      expect(await startup, 0);
      expect(DownloadWrapperBinding.addTask(savePath: dir.path, url: url).isSuccess, isTrue);
      final snapshots = await DownloadWrapperBinding.loadInitialTasks();
      expect(snapshots.single.key, key);
      expect(snapshots.single.status, TaskStatus.queued);

      Future<void> waitForStatus(TaskStatus status) async {
        final task = TaskManager.instance[key]!;
        if (task.taskStatus == status) return;
        final changed = Completer<void>();
        void check() {
          if (!changed.isCompleted && task.taskStatus == status) changed.complete();
        }

        task.addListener(check);
        try {
          await changed.future.timeout(const Duration(seconds: 5));
        } finally {
          task.removeListener(check);
        }
      }

      final loading = handler.loadTasks();
      expect(DownloadWrapperBinding.pauseTask(key).code, DwReason.none);
      await loading;
      await waitForStatus(TaskStatus.paused);
      expect(DownloadWrapperBinding.resumeTask(key).code, DwReason.none);
      await waitForStatus(TaskStatus.queued);
      expect(await DownloadWrapperBinding.setConfig(clientId: client, documentPath: dir.path, maxRetries: 2), 0);
      expect(DownloadWrapperBinding.listTasks().single.key, key);
    } finally {
      handler.destroy();
      await dir.delete(recursive: true);
    }
  }, skip: Platform.environment['DW_LIB_PATH'] == null);
}
