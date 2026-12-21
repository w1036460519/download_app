import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:download_app/download_task.dart';
import 'package:download_app/engine/download_task_handler.dart';
import 'package:download_app/engine/download_engine_binding.dart';
import 'package:download_app/task_manager.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final enginePath = Platform.environment['DW_LIB_PATH'];
  test('原生库仅保留引擎启停入口，旧任务、回调及内存管理入口已移除', () {
    final engine = DynamicLibrary.open(enginePath!);
    addTearDown(engine.close);
    expect(engine.providesSymbol('engine_start'), isTrue);
    expect(engine.providesSymbol('engine_stop'), isTrue);
    for (final symbol in [
      'download_abi_version',
      'set_config',
      'add_task',
      'pause_task',
      'resume_task',
      'delete_task',
      'get_task',
      'list_tasks',
      'parse_task',
      'get_files',
      'set_progress_callback',
      'claim_task_event',
      'release_task_result',
    ]) {
      expect(engine.providesSymbol(symbol), isFalse, reason: symbol);
    }
  }, skip: enginePath == null);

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

  test('启动保留网络策略，快照加载期间的变更和后续删除均同步至列表', () async {
    final dir = await Directory.systemTemp.createTemp('startup-ffi-');
    const client = 'startup-test';
    const url = 'http://127.0.0.1:54321/startup.zip';
    final handler = DownloadTaskHandler.instance;
    handler.initialize();
    try {
      if (Platform.isWindows) {
        // flutter test 使用 flutter_tester.exe，不要求它加载桌面端的 flutter_windows.dll。
        final arch = Abi.current() == Abi.windowsArm64 ? 'arm64' : 'x64';
        final runtime = DownloadEngineBinding.runtime;
        expect(runtime, contains('exe=$arch '));
        expect(runtime, contains('rust=$arch'));
        expect(runtime, contains('rustApi=http-v1 '));
      }
      expect(await DownloadEngineBinding.setNetworkPolicy(networkType: 0, allowMobileData: false), 0);
      final startup = DownloadEngineBinding.setConfig(clientId: client, documentPath: dir.path, loopbackOnly: true);
      expect(await DownloadEngineBinding.setNetworkPolicy(networkType: 2, allowMobileData: false), 0);
      expect(await startup, 0);
      expect((await DownloadEngineBinding.addTask(savePath: dir.path, url: url)).isSuccess, isTrue);
      final snapshots = await DownloadEngineBinding.loadInitialTasks();
      final key = snapshots.single.key;
      expect(key.naturalKey, url);
      expect(key.kernelId, isNotNull);
      expect(snapshots.single.status, TaskStatus.queued);

      Future<void> waitForStatus(TaskStatus? status) async {
        final manager = TaskManager.instance;
        if (manager[key]?.taskStatus == status) return;
        final changed = Completer<void>();
        void check() {
          if (!changed.isCompleted && manager[key]?.taskStatus == status) changed.complete();
        }

        manager.addListener(check);
        try {
          await changed.future.timeout(const Duration(seconds: 5));
        } finally {
          manager.removeListener(check);
        }
      }

      final loading = handler.loadTasks();
      expect((await DownloadEngineBinding.pauseTask(key)).code, DwReason.none);
      await loading;
      await waitForStatus(TaskStatus.paused);
      expect((await DownloadEngineBinding.resumeTask(key)).code, DwReason.none);
      await waitForStatus(TaskStatus.queued);
      expect(
        await DownloadEngineBinding.setConfig(
          clientId: client,
          documentPath: dir.path,
          loopbackOnly: true,
          maxConcurrentDownloads: 2,
        ),
        0,
      );
      expect((await DownloadEngineBinding.listTasks()).single.key, key);
      // 直接通过桥删除，列表必须靠下一次快照移除该任务。
      expect((await DownloadEngineBinding.deleteTask(key)).code, DwReason.none);
      await waitForStatus(null);
      expect(TaskManager.instance.tasks, isEmpty);
      expect((await DownloadEngineBinding.deleteTask(key)).code, DwReason.error);
    } finally {
      handler.destroy();
      await dir.delete(recursive: true);
    }
  }, skip: enginePath == null);
}
