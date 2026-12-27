import 'dart:async';

import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/generated/engine.pb.dart' as pb;
import 'package:download_app/engine/models/task_snapshot.dart';
import 'package:download_app/engine/remote_subscription.dart';
import 'package:flutter_test/flutter_test.dart';

class _Remote {
  final events = StreamController<pb.Event>.broadcast(sync: true);
  final requests = <Completer<List<TaskSnapshot>>>[];
  final resets = <bool>[];
  final notices = <String>[];
  int published = 0;
  late final RemoteSubscription sub;
  _Remote() {
    sub = RemoteSubscription(
      events: events.stream,
      localId: 'A',
      remoteId: 'B',
      read: (full) {
        resets.add(full);
        requests.add(Completer<List<TaskSnapshot>>());
        return requests.last.future;
      },
      publish: (_) => published++,
      report: notices.add,
    );
  }
  void send(pb.Event_Kind kind, [String id = 'B']) => events.add(pb.Event(clientId: id, kind: kind));
  void close() {
    sub.dispose();
    unawaited(events.close());
  }
}

void main() {
  testWidgets('读取对方实际授权，未授权查看时不请求列表，断线时收起操作', (tester) async {
    final events = StreamController<pb.Event>.broadcast(sync: true);
    var allowed = <String>{'add'};
    Set<String> shown = {};
    var reads = 0;
    final sub = RemoteSubscription(
      events: events.stream,
      localId: 'A',
      remoteId: 'B',
      loadPermissions: () async => allowed,
      onPermissions: (value) => shown = value,
      read: (full) async {
        reads++;
        return [];
      },
      publish: (_) {},
      report: (_) {},
    );
    await tester.pump();
    expect(shown, {'add'});
    expect(reads, 0);
    allowed = {'view', 'play'};
    events.add(pb.Event(clientId: 'B', kind: pb.Event_Kind.READY));
    await tester.pump();
    expect(shown, allowed);
    expect(reads, 1);
    events.add(pb.Event(clientId: 'B', kind: pb.Event_Kind.OFFLINE));
    expect(shown, isEmpty);
    sub.dispose();
    await events.close();
  });

  testWidgets('远端离线后忽略晚到的成功响应和过期通知，重连全量同步', (tester) async {
    final r = _Remote();
    r.send(pb.Event_Kind.OFFLINE);
    r.send(pb.Event_Kind.CHANGED);
    r.requests.single.complete([]);
    await tester.pump();
    expect(r.notices.single, '设备离线');
    expect(r.published, 0);
    expect(r.requests, hasLength(1));
    r.send(pb.Event_Kind.READY);
    r.requests.last.complete([]);
    await tester.pump();
    expect(r.resets, [true, true]);
    expect(r.published, 1);
    r.close();
  });
  testWidgets('合并变化，忽略其他设备，网关重连优先于未完成的增量', (tester) async {
    final r = _Remote();
    r.send(pb.Event_Kind.READY, 'C');
    for (var n = 0; n < 20; n++) {
      r.send(pb.Event_Kind.CHANGED);
    }
    r.requests.single.complete([]);
    await tester.pump();
    expect(r.resets, [true, false]);
    r.send(pb.Event_Kind.READY, 'A');
    r.requests.last.completeError(EngineRequestError(2, 'old'));
    await tester.pump();
    expect(r.resets, [true, false, true]);
    expect(r.notices, isEmpty);
    r.close();
    r.requests.last.complete([]);
    await tester.pump();
    expect(r.published, 1);
  });
  testWidgets('临时失败按一二四秒重试并停止，权限错误不重试', (tester) async {
    final r = _Remote();
    for (final n in [1, 2, 4, 8]) {
      r.requests.last.completeError(EngineRequestError(2, 'offline'));
      await tester.pump();
      await tester.pump(Duration(seconds: n));
    }
    expect(r.resets, [true, true, true, true]);
    r.sub.refresh();
    r.requests.last.completeError(EngineRequestError(4, 'denied'));
    await tester.pump();
    await tester.pump(const Duration(minutes: 1));
    expect(r.requests, hasLength(5));
    r.close();
  });
  testWidgets('离开远程页面即取消等待中的重试', (tester) async {
    final r = _Remote();
    r.requests.single.completeError(EngineRequestError(2, 'disconnected'));
    await tester.pump();
    r.close();
    await tester.pump(const Duration(minutes: 1));
    expect(r.requests, hasLength(1));
  });
}
