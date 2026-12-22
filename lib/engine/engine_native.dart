import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;

import '../diagnostics/windows_runtime.dart';
import '../log_manager.dart';
import 'engine_http.dart';

typedef _Start = Int32 Function(Pointer<Utf8>);

/// 通过两个原生入口启停本机服务。启动成功后，任务操作都走 HTTP。
class EngineHost {
  DynamicLibrary? _library;
  late int _startAddress;
  late void Function() _stop;
  String? runtime;

  void initialize() {
    if (_library != null) return;
    final DynamicLibrary library;
    try {
      library = _loadLibrary();
    } catch (error) {
      // 系统加载器的错误可能包含完整安装路径。
      final override = Platform.environment['DW_LIB_PATH']?.isNotEmpty == true;
      LogManager.instance.e('[引擎] 原生库加载失败 abi=${Abi.current()} override=$override type=${error.runtimeType}');
      rethrow;
    }
    if (!library.providesSymbol('engine_start') || !library.providesSymbol('engine_stop')) {
      LogManager.instance.e('[引擎] 缺少 engine_start 或 engine_stop，请检查库版本 abi=${Abi.current()}');
      throw StateError('下载库缺少 HTTP 引擎入口，请同步当前 Rust 构建产物并重新构建 App');
    }
    _startAddress = library.lookup<NativeFunction<_Start>>('engine_start').address;
    _stop = library.lookupFunction<Void Function(), void Function()>('engine_stop');
    _library = library;
    if (Platform.isWindows) runtime = windowsRuntime(library);
  }

  Future<EngineHttp> start(Map<String, dynamic> config) async {
    initialize();
    // 每次启动（包括热重启）都换一枚令牌，旧客户端无法再操作下载任务。
    final random = Random.secure();
    final token = List.generate(32, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final json = jsonEncode({...config, 'auth_token': token});
    final port = await _start(_startAddress, json);
    // engine_start 成功返回回环端口，失败返回负错误码。
    if (port <= 0) {
      LogManager.instance.e('[引擎] engine_start 失败 code=$port');
      throw StateError('本机下载服务启动失败 (code=${-port})');
    }
    // 本机请求不应将令牌发送给系统代理。
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    return EngineHttp(
      Uri.http('127.0.0.1:$port', '/'),
      IOClient(client),
      token: token,
      onWarning: LogManager.instance.w,
      onStorageError: LogManager.instance.e,
    );
  }

  // 只把函数地址和 JSON 复制到后台 isolate，不传递 DynamicLibrary 等本机资源。
  static Future<int> _start(int address, String json) => Isolate.run(() {
    final start = Pointer<NativeFunction<_Start>>.fromAddress(address).asFunction<int Function(Pointer<Utf8>)>();
    return using((arena) => start(json.toNativeUtf8(allocator: arena)));
  });

  void stop() {
    if (_library != null) _stop();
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
