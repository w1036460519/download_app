import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:download_app/diagnostics/render_diagnostics.dart';
import 'package:download_app/diagnostics/windows_runtime.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

FrameTiming frame(int start, int ui, int raster) => FrameTiming(
  vsyncStart: start,
  buildStart: start + 1000,
  buildFinish: start + 1000 + ui,
  rasterStart: start + 1000 + ui,
  rasterFinish: start + 1000 + ui + raster,
  rasterFinishWallTime: 1700000000000000 + start + 1000 + ui + raster,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const graphics = MethodChannel('leopard/graphics');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(graphics, null));

  test('GPU 诊断保留实际适配器名称和软件渲染标识', () async {
    for (final software in [true, false]) {
      final result = 'adapter="Test Adapter" software=$software vendorId=0x1234 deviceId=0x5678';
      messenger.setMockMethodCallHandler(graphics, (call) async {
        expect(call.method, 'adapterInfo');
        return result;
      });
      expect(await graphicsAdapterInfo(), result);
    }
  });

  test('无原生通道、空响应或读取失败时不误判为软件渲染', () async {
    expect(await graphicsAdapterInfo(), contains('software=unknown'));
    messenger.setMockMethodCallHandler(graphics, (_) async => '');
    expect(await graphicsAdapterInfo(), contains('reason=empty_reply'));
    messenger.setMockMethodCallHandler(graphics, (_) async => throw PlatformException(code: 'failed'));
    expect(await graphicsAdapterInfo(), contains('software=unknown'));
  });

  test('识别两个 Windows 架构，已同步的内核 DLL 同时校验真实 PE 头', () async {
    for (final (arch, machine) in [('arm64', 0xaa64), ('x64', 0x8664)]) {
      final bytes = ByteData(70)
        ..setUint16(0, 0x5a4d, Endian.little)
        ..setUint32(60, 64, Endian.little)
        ..setUint32(64, 0x4550, Endian.little)
        ..setUint16(68, machine, Endian.little);
      expect(peArchitecture(bytes), arch);
      final dll = File('windows/native/download-kernel-windows-$arch.dll');
      if (!await dll.exists()) continue;
      final header = await dll.openRead(0, 4096).fold(BytesBuilder(), (b, data) => b..add(data));
      expect(peArchitecture(ByteData.sublistView(header.takeBytes())), arch);
    }
  });

  test('不完整的 PE 头和越界偏移都标记为未知', () {
    expect(peArchitecture(ByteData(0)), 'unknown');
    final data = ByteData(64)
      ..setUint16(0, 0x5a4d, Endian.little)
      ..setUint32(60, 0xffffffff, Endian.little);
    expect(peArchitecture(data), 'unknown');
  });

  test('统计 UI、光栅、慢帧与跨窗口空闲间隔，汇总后清空计数', () {
    final window = FrameWindow();
    expect(window.drain(60), isNull);
    window.add(frame(0, 2000, 3000));
    window.add(frame(16667, 18000, 90000));
    final report = window.drain(60)!;
    expect(report, contains('worstUi/Raster/WaitUs=18000/90000/1000'));
    expect(report, contains('frames=2 budgetMs=16.67'));
    expect(report, contains('ui=2.00/18.00/18.00/18.00'));
    expect(report, contains('raster=3.00/90.00/90.00/90.00'));
    expect(report, contains('gap=16.67/16.67/16.67/16.67'));
    expect(report, contains('uiOver=1 rasterOver=1 totalOver16/33/100ms=1/1/1'));
    expect(window.drain(60), isNull);
    window.add(frame(3000000, 9000, 3000));
    final next = window.drain(120)!;
    expect(next, contains('frames=1 budgetMs=8.33'));
    expect(next, contains('gap=- gapsOver250ms=1 uiOver=1 rasterOver=0 totalOver16/33/100ms=0/0/0'));
  });

  test('百分位按最近秩取值，未知刷新率按 60 Hz 计算', () {
    final window = FrameWindow();
    for (var i = 1; i <= 100; i++) {
      window.add(frame(i * 120000, (101 - i) * 1000, 500));
    }
    final line = window.drain(0)!;
    expect(line, contains('budgetMs=16.67'));
    expect(line, contains('ui=50.00/95.00/99.00/100.00'));
  });
}
