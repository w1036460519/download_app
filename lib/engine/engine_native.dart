import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;

import '../diagnostics/windows_runtime.dart';
import '../log_manager.dart';
import 'engine_http.dart';
import 'kernel_compatibility.dart';

typedef _Start = Int32 Function();

/// 通过三个原生入口启停本机服务。启动成功后，任务操作都走 HTTP。
class EngineHost {
  late final DynamicLibrary _library = _loadLibrary();
  late int Function() _start, _port;
  void Function()? _stop;
  String? runtime;

  void initialize() {
    if (_stop != null) return;
    final DynamicLibrary library;
    try {
      library = _library;
    } catch (error) {
      // 系统加载器的错误可能包含完整安装路径。
      final override = Platform.environment['DW_LIB_PATH']?.isNotEmpty == true;
      LogManager.instance.e('[引擎] 原生库加载失败 abi=${Abi.current()} override=$override type=${error.runtimeType}');
      rethrow;
    }
    if (!library.providesSymbol('engine_start') || !library.providesSymbol('engine_stop')) {
      LogManager.instance.e('[引擎] 缺少 engine_start 或 engine_stop，请检查库版本 abi=${Abi.current()}');
      throw const KernelCompatibilityError();
    }
    if (!library.providesSymbol('engine_get_port')) throw const KernelCompatibilityError();
    _start = library.lookupFunction<_Start, int Function()>('engine_start');
    _port = library.lookupFunction<_Start, int Function()>('engine_get_port');
    _stop = library.lookupFunction<Void Function(), void Function()>('engine_stop');
    if (Platform.isWindows) runtime = windowsRuntime(library);
  }

  Future<EngineHttp> start(Map<String, dynamic> config) async {
    initialize();
    final code = _start();
    if (code != 0) throw StateError('引擎启动失败 ($code)');
    var port = _port();
    for (var n = 0; n < 100 && port <= 0; n++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      port = _port();
    }
    if (port <= 0) throw TimeoutException('引擎监听超时');
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    final http = EngineHttp(
      Uri.http('127.0.0.1:$port', '/'),
      IOClient(client),
      clientId: config['client_id'] as String,
      resolvePort: _port,
      onInfo: LogManager.instance.i,
      onWarning: LogManager.instance.w,
      onStorageError: LogManager.instance.e,
    );
    try {
      await http.read<void>('engine/init', config, (_) {});
      return http;
    } catch (_) {
      http.close();
      rethrow;
    }
  }

  void stop() {
    _stop?.call();
  }

  static DynamicLibrary _loadLibrary() {
    // 测试可显式指定原生库。iOS 将静态库链接进应用，直接从当前进程查找符号。
    final override = Platform.environment['DW_LIB_PATH'];
    if (override != null && override.isNotEmpty) return DynamicLibrary.open(override);
    if (Platform.isIOS) return DynamicLibrary.process();
    final name = switch (Abi.current()) {
      Abi.macosArm64 || Abi.macosX64 => 'download-kernel-macos-universal.dylib',
      Abi.linuxX64 => 'download-kernel-linux-x64.so',
      Abi.linuxArm64 => 'download-kernel-linux-arm64.so',
      Abi.windowsX64 => 'download-kernel-windows-x64.dll',
      Abi.windowsArm64 => 'download-kernel-windows-arm64.dll',
      Abi.androidArm64 || Abi.androidX64 => 'libdownload_kernel.so',
      _ => throw UnsupportedError('Unsupported ABI: ${Abi.current()}'),
    };
    try {
      // 从快捷方式启动时工作目录可能不同，Windows 和 Linux 都从可执行文件定位依赖。
      final directory = p.dirname(Platform.resolvedExecutable);
      if (Platform.isLinux) return DynamicLibrary.open(p.join(directory, 'lib', name));
      if (Platform.isWindows) return DynamicLibrary.open(p.join(directory, name));
      return DynamicLibrary.open(name);
    } on ArgumentError {
      if (Platform.isMacOS) return DynamicLibrary.process();
      rethrow;
    }
  }
}
