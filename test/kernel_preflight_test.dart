import 'dart:io';

import 'package:download_app/engine/engine_http.dart';
import 'package:download_app/engine/engine_native.dart';
import 'package:download_app/engine/kernel_compatibility.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final library = Platform.environment['DW_LIB_PATH'];
  // 升级回归时以 DW_LIB_PATH 指向旧的真实库，只验证拒绝逻辑，不接触应用数据。
  const incompatible = bool.fromEnvironment('EXPECT_INCOMPATIBLE_KERNEL');
  test('旧内核在打开存储前返回可展示的兼容性错误', () async {
    final root = await Directory.systemTemp.createTemp('kernel-preflight-old-');
    final host = EngineHost();
    try {
      final result = host.start({'client_id': 'preflight', 'document_path': root.path, 'loopback_only': true});
      await expectLater(result, throwsA(isA<KernelCompatibilityError>()));
      expect(await root.list().isEmpty, isTrue);
    } finally {
      host.stop();
      await root.delete(recursive: true);
    }
  }, skip: library == null || !incompatible);

  test('启动前核对接口版本，重新探测不改变现有令牌和会话', () async {
    final root = await Directory.systemTemp.createTemp('kernel-preflight-');
    final host = EngineHost();
    try {
      host.initialize();
      expect(await root.list().isEmpty, isTrue);
      final client = await host.start({
        'client_id': 'preflight',
        'document_path': root.path,
        'loopback_only': true,
        'start_offline': true,
      });
      try {
        Future<JsonObject> session() => client.read('v1/session', null, (data) => data as JsonObject);
        final before = await session();
        final kernel = before['kernel'] as JsonObject;
        expect(kernel['api_version'], kernelApiVersion);
        expect(kernel['task_states'], isTrue);
        expect(before['sharing_enabled'], isTrue);
        expect(kernel['version'], matches(RegExp(r'^\d+\.\d+\.\d+$')));
        expect(kernel, contains('build'));
        expect(kernel['build'], anyOf(isNull, matches(RegExp(r'^(?:[a-fA-F0-9]{40}|[a-fA-F0-9]{64})$'))));
        expect(before['online'], isFalse);
        EngineHost().initialize();
        final after = await session();
        expect(after['kernel'], kernel);
        expect(after['online'], isFalse);
        expect(after['network']['epoch'], before['network']['epoch']);
      } finally {
        client.close();
      }
    } finally {
      host.stop();
      await root.delete(recursive: true);
    }
  }, skip: library == null || incompatible);
}
