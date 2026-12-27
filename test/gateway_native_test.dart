import 'dart:async';
import 'dart:io';

import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/engine_native.dart';
import 'package:download_app/engine/kernel_tasks.dart';
import 'package:download_app/engine/task_subscription.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('前台恢复重新连接实际原生服务，保留任务且不重放添加', () async {
    const timeout = Duration(seconds: 8);
    final dir = await Directory.systemTemp.createTemp('gateway-resume');
    final host = EngineHost();
    addTearDown(() async {
      host.stop();
      await dir.delete(recursive: true);
    });
    final http = await host.start({
      'client_id': 'test',
      'document_path': dir.path,
      'start_offline': true,
      'loopback_only': true,
    });
    addTearDown(http.close);
    final tasks = KernelTasks(http, 'test');
    final writer = KernelTasks(http, 'test');
    final full = <int>[];
    final reloaded = Completer<void>();
    final changed = Completer<void>();
    final sub = TaskSubscription(
      http: http,
      synchronize: (reset) => tasks.synchronize(reconnect: reset),
      onReload: (items) {
        full.add(items.length);
        if (full.length == 2) reloaded.complete();
      },
      onChange: (_) {
        if (!changed.isCompleted) changed.complete();
      },
    );
    addTearDown(sub.stop);
    await sub.start().timeout(timeout);
    final result = await writer.addLink('http://127.0.0.1:12345/resume.bin', dir.path);
    expect(result.code, 0);
    await changed.future.timeout(timeout);
    final key = (await writer.list()).single.key;
    sub.resume();
    sub.resume();
    await reloaded.future.timeout(timeout);
    expect(full, [0, 1]);
    expect((await tasks.list()).single.key, key);
  }, skip: Platform.environment['DW_LIB_PATH'] == null);

  test('native protobuf and socket lifecycle', () async {
    final dir = await Directory.systemTemp.createTemp('gateway');
    final host = EngineHost();
    addTearDown(() async {
      host.stop();
      host.stop();
      await dir.delete(recursive: true);
    });
    final settings = {'client_id': 'test', 'document_path': dir.path, 'start_offline': true, 'loopback_only': true};
    final http = await host.start(settings);
    addTearDown(http.close);
    final again = await host.start(settings);
    again.close();
    final abort = Completer<void>();
    final events = StreamIterator(http.taskEvents(abort.future));
    addTearDown(() async {
      abort.complete();
      await events.cancel();
    });
    expect(await events.moveNext(), true);
    expect(events.current, TaskSignal.ready);
    final tasks = KernelTasks(http, 'test');
    expect(await tasks.list(), isEmpty);
    final add = await tasks.addLink('http://127.0.0.1:12345/test.bin', dir.path);
    expect(add.code, 0, reason: add.message);
    expect(await events.moveNext().timeout(const Duration(seconds: 5)), true);
    expect(events.current, TaskSignal.changed);
    final item = (await tasks.list()).single;
    expect((await tasks.control('Remove', item.key)).code, 0);
    expect(await tasks.list(), isEmpty);
  }, skip: Platform.environment['DW_LIB_PATH'] == null);
}
