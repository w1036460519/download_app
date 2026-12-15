import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../log_manager.dart';

/// 只保留本次操作。文件页随标签切换重建，复制和取消仍由同一个实例管理。
class FileImport extends ChangeNotifier {
  static final instance = FileImport();
  static const _channel = MethodChannel('leopard/file_import');
  final busy = ValueNotifier(false);
  final _clock = Stopwatch();
  Timer? _dismiss;
  String? message;
  String name = '';
  bool scanning = true;
  bool cancelling = false;
  int count = 0, completed = 0, copied = 0, total = -1, speed = 0;
  int _previous = 0;

  double? get fraction => scanning || total <= 0 ? null : (copied / total).clamp(0.0, 1.0);

  Future<void> start(String destination, {required bool folder}) async {
    if (busy.value) return;
    _dismiss?.cancel();
    message = null;
    name = '';
    scanning = true;
    cancelling = false;
    count = completed = copied = speed = _previous = 0;
    total = -1;
    _clock
      ..reset()
      ..start();
    busy.value = true;
    notifyListeners();
    _channel.setMethodCallHandler(_progress);
    try {
      final result = await _channel.invokeMethod<int>('start', {'destination': destination, 'folder': folder});
      if (result != null) {
        message = result == 0 ? '文件夹已导入' : '已导入 $result 个文件';
      } else if (cancelling) {
        message = '已取消，已导入的文件已保留';
      }
      if (message != null) _dismiss = Timer(const Duration(seconds: 3), dismiss);
    } catch (error) {
      LogManager.instance.e('[文件导入] $error');
      message = error is PlatformException ? error.message ?? '导入失败' : '导入失败';
    } finally {
      _channel.setMethodCallHandler(null);
      _clock.stop();
      busy.value = false;
      notifyListeners();
    }
  }

  Future<void> _progress(MethodCall call) async {
    if (call.method != 'progress' || !busy.value) return;
    final data = call.arguments as Map;
    final started = scanning && data['scanning'] == false;
    scanning = data['scanning'] as bool;
    name = data['name'] as String;
    count = data['count'] as int;
    completed = data['completed'] as int;
    copied = data['copied'] as int;
    total = data['total'] as int;
    if (started) _clock.reset();
    final elapsed = _clock.elapsedMilliseconds;
    if (!scanning && elapsed >= 500) {
      speed = (copied - _previous) * 1000 ~/ elapsed;
      _previous = copied;
      _clock.reset();
    }
    notifyListeners();
  }

  Future<void> cancel() async {
    if (!busy.value || cancelling) return;
    cancelling = true;
    notifyListeners();
    try {
      await _channel.invokeMethod<void>('cancel');
    } catch (error) {
      LogManager.instance.w('[文件导入] 取消失败 $error');
      cancelling = false;
      notifyListeners();
    }
  }

  void dismiss() {
    _dismiss?.cancel();
    message = null;
    notifyListeners();
  }
}
