import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../log_manager.dart';

/// 每次打开播放器记录一次入口方向，播放列表内切换视频不改变它。
class PlayerOrientation {
  PlayerOrientation(this.initial);

  final Orientation initial;
  static PlayerOrientation? _owner;
  Orientation? _requested;
  Completer<void>? _restored;
  bool _closing = false;

  Future<void> rotate(Orientation target) async {
    if (_closing) return;
    _owner = this;
    _requested = target;
    await _apply(target);
  }

  void onLayout(Orientation current) {
    if (current == initial && _restored?.isCompleted == false) _restored!.complete();
  }

  Future<void> restore(Orientation current) async {
    _closing = true;
    if (_owner != this) return;
    // 快速返回时，窗口可能尚未响应上一次旋转请求。
    if (current == initial && _requested == initial) return;
    final restored = _restored = Completer<void>();
    if (!await _apply(initial)) return;
    _requested = initial;
    if (current != initial) {
      // 分屏等场景下系统可能拒绝旋转，不能因此阻塞返回。
      await restored.future.timeout(const Duration(milliseconds: 800), onTimeout: () {});
    }
  }

  Future<void> release() async {
    _closing = true;
    if (_owner != this) return;
    _owner = null;
    // 路由直接销毁时兜底。正常返回后保持入口方向，不再请求系统自动旋转。
    if (_requested != initial) await _apply(initial);
  }

  static Future<bool> _apply(Orientation orientation) async {
    try {
      await SystemChrome.setPreferredOrientations(switch (orientation) {
        Orientation.landscape => [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
        Orientation.portrait => [DeviceOrientation.portraitUp],
      }).timeout(const Duration(seconds: 1));
      return true;
    } catch (error) {
      LogManager.instance.w('[播放器] 设置方向失败 $orientation $error');
      return false;
    }
  }
}
