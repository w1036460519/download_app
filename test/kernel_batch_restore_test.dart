import 'dart:io';

import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/engine_native.dart';
import 'package:download_app/engine/kernel_tasks.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('内核重启后一次读取任务，沿用原实例和暂停意图，Flutter 不写来源文件', () async {
    const client = 'batch-restore';
    final root = await Directory.systemTemp.createTemp('kernel-batch-');
    addTearDown(() => root.delete(recursive: true));
    final host = EngineHost();
    addTearDown(host.stop);
    Future<EngineHttp> start() =>
        host.start({'document_path': root.path, 'client_id': client, 'start_offline': true, 'loopback_only': true});

    var http = await start();
    addTearDown(() => http.close());
    final initial = KernelTasks(http, client);
    final destination = p.join(root.path, 'downloads');
    for (final name in ['first', 'second', 'encoded', 'paused', 'last']) {
      final link = 'http://127.0.0.1:45550/$name';
      final added = await initial.addLink(name == 'encoded' ? Uri.encodeComponent(link) : link, destination);
      expect(added.isSuccess, isTrue, reason: added.message);
    }
    final keys = {for (final item in await initial.list()) item.name: item.key};
    expect(keys.keys, unorderedEquals(['first', 'second', 'encoded', 'paused', 'last']));
    expect((await initial.control('Pause', keys['paused']!)).isSuccess, isTrue);
    expect((await initial.control('Remove', keys.remove('second')!)).isSuccess, isTrue);
    http.close();
    host.stop();
    http = await start();
    final reopened = KernelTasks(http, client);
    final rows = await reopened.list();
    expect({for (final row in rows) row.name: row.key}, keys);
    expect(rows.singleWhere((row) => row.name == 'paused').status, TaskStatus.paused);
    expect((await reopened.control('Resume', keys['paused']!)).isSuccess, isTrue);
    expect((await reopened.list()).singleWhere((row) => row.name == 'paused').status, isNot(TaskStatus.paused));
    final app = Directory(p.join(root.path, 'application'));
    expect(await Directory(p.join(app.path, 'db')).exists(), isTrue);
    expect(
      await app
          .list(recursive: true)
          .any(
            (f) =>
                f.path.endsWith('.json') || p.basename(f.path).startsWith('sources-') || f.path.endsWith('.removing'),
          ),
      isFalse,
    );
  }, skip: Platform.environment['DW_LIB_PATH'] == null);
}
