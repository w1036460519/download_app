import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:download_app/components/task_sharing_control.dart';
import 'package:download_app/download_detail_page.dart';
import 'package:download_app/download_task.dart';
import 'package:download_app/engine/download_engine_binding.dart';
import 'package:download_app/engine/engine_config.dart';
import 'package:download_app/task_status.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _bt = TaskKey(clientId: 'test', keyType: kKeyTypeBt, naturalKey: 'bt', kernelId: (1, 2));
const _ed = TaskKey(clientId: 'test', keyType: kKeyTypeEd2k, naturalKey: 'ed', kernelId: (1, 3));

TaskSnapshot _snapshot(
  TaskKey key, {
  TaskStatus status = TaskStatus.completed,
  String share = 'Serving',
  bool stopped = false,
  String? failure,
}) => TaskSnapshot(
  key: key,
  name: 'demo',
  savePath: '/Downloads',
  status: status,
  totalSize: 100,
  totalDone: status == TaskStatus.completed ? 100 : 10,
  downloadRate: 0,
  uploadRate: 0,
  share: share,
  sharingStoppedByUser: stopped,
  failureKind: failure,
  createdAtMs: 1,
  isDelete: false,
);

DwResult<TaskDetails> _reply(TaskSnapshot snapshot) => DwResult(code: 0, data: (snapshot: snapshot, files: const []));

Future<void> _tap(WidgetTester tester, String label) async {
  final button = find.text(label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() => messenger.setMockMethodCallHandler(channel, (_) async => '/test'));
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  // LocalStore 复用同一个 Future，不能绑定到任何一个组件测试的虚拟时钟。
  Future<void> configure(WidgetTester tester, {bool enabled = true, int ratio = 0}) => tester.runAsync(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('seeding_enabled', enabled);
    await prefs.setInt('seed_ratio_limit', ratio);
    await EngineConfig.instance.initialize();
  });

  for (final desktop in [true, false]) {
    testWidgets(desktop ? '桌面 BT 完成后可停止和恢复分享，慢回执不重复提交' : '移动端 ED2K 暂停时可修改分享策略，下载保持暂停', (tester) async {
      await configure(tester);
      final key = desktop ? _bt : _ed;
      final status = desktop ? TaskStatus.completed : TaskStatus.paused;
      final task = DownloadTask(key: key, savePath: '/Downloads', taskStatus: status);
      addTearDown(task.dispose);
      final pending = Completer<void>();
      final stale = Completer<DwResult<TaskDetails>>();
      var reads = 0;
      final changes = <bool>[];
      var stopped = false;
      await tester.pumpWidget(
        CupertinoApp(
          home: DownloadDetailPage(
            task: task,
            onCollapse: desktop ? () {} : null,
            readTask: (id) async {
              if (++reads == 2) return stale.future;
              final share = desktop ? 'Serving' : 'Paused';
              return _reply(_snapshot(id, status: status, stopped: stopped, share: stopped ? 'Stopped' : share));
            },
            setSharingStopped: (target, value) async {
              expect(target, same(task));
              changes.add(value);
              await pending.future;
              stopped = value;
              return null;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('跟随全局（不限倍率）'), findsOneWidget);
      task.totalDone = 10;
      expect(reads, 2);
      await _tap(tester, '停止分享');
      expect(changes, [true]);
      final button = find.ancestor(of: find.text('停止分享'), matching: find.byType(CupertinoButton));
      expect(tester.widget<CupertinoButton>(button).onPressed, isNull);
      expect(find.text('手动停止'), findsNothing);
      pending.complete();
      await tester.pumpAndSettle();
      expect(reads, 2, reason: '分享回执不触发额外的详情查询');
      task.applyUpdate((_) {});
      stale.complete(_reply(_snapshot(key, status: status)));
      await tester.pumpAndSettle();
      expect(reads, 3, reason: '旧查询期间收到变更通知后只补读一次');
      expect(find.text('手动停止'), findsOneWidget);
      expect(find.text('已停止'), findsOneWidget);
      await _tap(tester, '恢复跟随全局');
      expect(changes, [true, false]);
      expect(reads, 3);
      task.applyUpdate((_) {});
      await tester.pumpAndSettle();
      expect(reads, 4);
      expect(find.text('跟随全局（不限倍率）'), findsOneWidget);
      expect(find.text(desktop ? '分享中' : '已暂停'), findsOneWidget);
      expect(task.taskStatus, status);
    });
  }

  testWidgets('全局关闭时撤销手动停止，仍然显示全局关闭且不会启用全局分享', (tester) async {
    await configure(tester, enabled: false);
    final task = DownloadTask(key: _bt, savePath: '/Downloads', taskStatus: TaskStatus.completed);
    addTearDown(task.dispose);
    var stopped = true;
    await tester.pumpWidget(
      CupertinoApp(
        home: DownloadDetailPage(
          task: task,
          readTask: (key) async => _reply(_snapshot(key, share: 'Stopped', stopped: stopped)),
          setSharingStopped: (_, value) async {
            stopped = value;
            return null;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, '恢复跟随全局');
    expect(stopped, isFalse);
    task.applyUpdate((_) {});
    await tester.pumpAndSettle();
    expect(EngineConfig.instance.seedingEnabled, isFalse);
    expect(find.text('跟随全局（已关闭）'), findsOneWidget);
    expect(find.text('已停止'), findsOneWidget);
    expect(find.text('保持停止'), findsOneWidget);
  });

  testWidgets('倍率达标时展示全局目标，操作失败保留已确认状态并允许重试', (tester) async {
    await configure(tester, ratio: 3);
    final task = DownloadTask(key: _ed, savePath: '/Downloads', taskStatus: TaskStatus.completed);
    addTearDown(task.dispose);
    await tester.pumpWidget(
      CupertinoApp(
        home: DownloadDetailPage(
          task: task,
          readTask: (key) async => _reply(_snapshot(key, share: 'TargetReached')),
          setSharingStopped: (_, _) async => '操作未确认',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已达分享目标'), findsOneWidget);
    await _tap(tester, '停止分享');
    expect(find.text('操作未确认'), findsOneWidget);
    await _tap(tester, '好');
    expect(find.text('跟随全局（3 倍）'), findsOneWidget);
    expect(find.text('手动停止'), findsNothing);
    final button = find.ancestor(of: find.text('停止分享'), matching: find.byType(CupertinoButton));
    expect(tester.widget<CupertinoButton>(button).onPressed, isNotNull);
  });

  testWidgets('只允许操作有实例号的 P2P 任务，删除中或存储复核受阻时禁用', (tester) async {
    await configure(tester);
    Future<void> show(TaskSnapshot detail) => tester.pumpWidget(
      CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 270,
            child: TaskSharingControl(detail: detail, onChanged: (_) => fail('不应提交命令')),
          ),
        ),
      ),
    );
    for (final key in [
      const TaskKey(clientId: 'test', keyType: kKeyTypeBt, naturalKey: 'local'),
      const TaskKey(clientId: 'test', keyType: kKeyTypeHttp, naturalKey: 'http', kernelId: (1, 4)),
    ]) {
      await show(_snapshot(key));
      expect(find.text('分享策略'), findsNothing);
    }
    for (final state in [
      _snapshot(_bt, status: TaskStatus.deleting),
      _snapshot(_ed, status: TaskStatus.error, failure: 'recovery_blocked'),
    ]) {
      await show(state);
      expect(tester.widget<CupertinoButton>(find.byType(CupertinoButton)).onPressed, isNull);
    }
  });
}
