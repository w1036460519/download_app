import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart' show FlutterVersion, MethodChannel;

Future<String> graphicsAdapterInfo() async {
  try {
    final info = await const MethodChannel('leopard/graphics').invokeMethod<String>('adapterInfo');
    if (info != null && info.isNotEmpty) return info;
    return 'adapter=unknown software=unknown reason=empty_reply';
  } catch (error) {
    // 诊断失败不能阻塞启动，也不能据此断定已回退软件渲染。
    return 'adapter=unknown software=unknown reason=${error.runtimeType}';
  }
}

String machineName(int machine) => switch (machine) {
  0xaa64 => 'arm64',
  0x8664 => 'x64',
  0x14c => 'x86',
  0xa641 => 'arm64ec',
  _ => 'unknown',
};

String peArchitecture(ByteData bytes) {
  if (bytes.lengthInBytes < 64 || bytes.getUint16(0, Endian.little) != 0x5a4d) return 'unknown';
  final pe = bytes.getUint32(60, Endian.little);
  if (pe + 6 > bytes.lengthInBytes || bytes.getUint32(pe, Endian.little) != 0x4550) return 'unknown';
  return machineName(bytes.getUint16(pe + 4, Endian.little));
}

/// 只读取本进程已加载模块的 PE 头，不根据安装包名称或磁盘上存在的 DLL 推断。
String windowsRuntime(DynamicLibrary rust, int? abi) {
  final process = Abi.current();
  final info =
      'dartAbi=$process flutterVersion=${FlutterVersion.version ?? "unknown"} '
      'engineRevision=${FlutterVersion.engineRevision ?? "unknown"} rustAbi=${abi ?? "unknown"}';
  if (!Platform.isWindows) return info;
  try {
    return using((arena) {
      final kernel = DynamicLibrary.open('kernel32.dll');
      arena.onReleaseAll(kernel.close);
      final current = kernel.lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>('GetCurrentProcess')();
      final module = kernel
          .lookupFunction<Pointer<Void> Function(Pointer<Utf16>), Pointer<Void> Function(Pointer<Utf16>)>(
            'GetModuleHandleW',
          );
      final read = kernel
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Void>, Pointer<Uint8>, UintPtr, Pointer<UintPtr>),
            int Function(Pointer<Void>, Pointer<Void>, Pointer<Uint8>, int, Pointer<UintPtr>)
          >('ReadProcessMemory');
      final header = arena<Uint8>(4096);
      String arch(Pointer<Void> base) {
        if (base == nullptr || read(current, base, header, 4096, nullptr) == 0) return 'unknown';
        return peArchitecture(ByteData.sublistView(header.asTypedList(4096)));
      }

      var native = 'unknown';
      var emulated = 'unknown';
      if (kernel.providesSymbol('IsWow64Process2')) {
        final check = kernel
            .lookupFunction<
              Int32 Function(Pointer<Void>, Pointer<Uint16>, Pointer<Uint16>),
              int Function(Pointer<Void>, Pointer<Uint16>, Pointer<Uint16>)
            >('IsWow64Process2');
        final guest = arena<Uint16>();
        final host = arena<Uint16>();
        if (check(current, guest, host) != 0) {
          native = machineName(host.value);
          emulated = (guest.value != 0 || (native == 'arm64' && process == Abi.windowsX64)).toString();
        }
      }
      final flutter = module('flutter_windows.dll'.toNativeUtf16(allocator: arena));
      return '$info windows=$native emulated=$emulated exe=${arch(module(nullptr))} '
          'flutterEngine=${arch(flutter)} rust=${arch(rust.handle)}';
    });
  } catch (e) {
    return '$info probeError=${e.runtimeType}';
  }
}
