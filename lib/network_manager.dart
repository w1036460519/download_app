import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'engine/download_engine_binding.dart';
import 'log_manager.dart';
import 'settings_manager.dart';

/// 网络类型（简化为下载策略所需的三态）
enum NetworkType {
  /// WiFi 或有线网络
  wifi,

  /// 蜂窝移动网络
  mobile,

  /// 无网络
  none,
}

/// 先接收系统事件，再读取启动或回前台时的快照。只接受最近一次检测之后没有被事件覆盖的结果。
final class MobileNetworkMonitor {
  MobileNetworkMonitor(this._connectivity, this._onType);

  final Connectivity _connectivity;
  final void Function(NetworkType) _onType;
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Timer? _retry;
  bool _closed = false;
  int _revision = 0;
  int _delay = 1;

  Future<void> refresh() async {
    if (_closed) return;
    _retry?.cancel();
    final revision = ++_revision;
    try {
      _subscription ??= _connectivity.onConnectivityChanged.listen(
        _received,
        onError: _lost,
        onDone: () => _lost(null),
        cancelOnError: true,
      );
      final results = await _connectivity.checkConnectivity().timeout(const Duration(seconds: 3));
      if (revision == _revision) _received(results);
    } catch (error) {
      if (revision == _revision) _unavailable(error);
    }
  }

  void _received(List<ConnectivityResult> results) {
    if (_closed) return;
    _revision++;
    _retry?.cancel();
    _delay = 1;
    if (results.contains(ConnectivityResult.wifi) || results.contains(ConnectivityResult.ethernet)) {
      _onType(NetworkType.wifi);
    } else if (results.contains(ConnectivityResult.mobile)) {
      _onType(NetworkType.mobile);
    } else {
      _onType(NetworkType.none);
    }
  }

  void _lost(Object? error) {
    // 监听出错或关闭后需要重新订阅。单次查询异常则保留监听，允许系统事件提前恢复。
    _subscription = null;
    _unavailable(error);
  }

  void _unavailable(Object? error) {
    if (_closed) return;
    _revision++;
    _onType(NetworkType.none);
    if (_delay == 1) {
      LogManager.instance.w('[NETWORK] 无法确认网络类型，保持离线并重试 type=${error.runtimeType}');
    }
    _retry?.cancel();
    _retry = Timer(Duration(seconds: _delay), refresh);
    _delay = (_delay * 2).clamp(1, 30);
  }

  void close() {
    _closed = true;
    _revision++;
    _retry?.cancel();
    unawaited(_subscription?.cancel());
  }
}

/// 网络管理器
///
/// 监听系统网络类型变更，结合用户偏好（[SettingsManager.mobileNetworkEnabled]）
/// 分开下发当前网络类型和移动网络开关。[allowed] 用于 App 侧判断。
///
/// 原生网络类型为无网络或未识别 0、WiFi 或有线 1、蜂窝 2。
///
/// 桌面平台不区分网络类型，仍然下发并复核用户禁网设置。
class NetworkManager {
  NetworkManager._();

  static NetworkManager? _instance;
  static NetworkManager get instance => _instance ??= NetworkManager._();

  MobileNetworkMonitor? _monitor;

  /// 当前网络类型
  NetworkType _currentType = NetworkType.none;
  NetworkType get currentType => _currentType;

  ({int networkType, bool allowMobileData, bool disabled})? _requestedPolicy;

  /// App 当前是否允许发起下载操作。
  bool _allowed = kIsWeb;
  bool get allowed => _allowed && (kIsWeb || DownloadEngineBinding.networkState.value == NetworkPolicyState.confirmed);

  /// 初始化：检测初始网络状态并启动监听
  Future<void> initialize() async {
    // Web 控制的是远端服务，不应将浏览器网络状态作为下载策略。
    if (kIsWeb) return;
    // 在任何插件调用前写入初始意图，保证移动端未知网络和已保存的禁网设置都不会放行。
    _currentType = _isDesktop ? NetworkType.wifi : NetworkType.none;
    await _syncDownloadPolicy();
    if (!identical(_instance, this)) return;
    if (_isDesktop) {
      LogManager.instance.i('[NETWORK] 桌面平台，跳过网络监听');
      return;
    }

    _monitor ??= MobileNetworkMonitor(Connectivity(), (type) {
      _currentType = type;
      reevaluate();
    });
    // 检测卡住时也可以离线启动，结果到达后再解除限制。
    refresh();
  }

  /// 从后台恢复时重读网络类型，相同的策略不重复通知内核。
  void refresh() => unawaited(_monitor?.refresh());

  /// 销毁：取消监听
  void destroy() {
    _monitor?.close();
    _monitor = null;
    _instance = null;
  }

  Future<void> _syncDownloadPolicy() async {
    final disabled = SettingsManager.instance.networkDisabled;
    _allowed = !disabled && _shouldAllowDownload(_currentType);
    final nativeType = switch (_currentType) {
      NetworkType.wifi => 1,
      NetworkType.mobile => 2,
      NetworkType.none => 0,
    };
    final allowMobileData = SettingsManager.instance.mobileNetworkEnabled ?? false;
    final policy = (networkType: nativeType, allowMobileData: allowMobileData, disabled: disabled);
    if (_requestedPolicy == policy) return;

    // 绑定层串行下发配置，先记录已请求值，避免 Wi-Fi → 蜂窝 → Wi-Fi 漏掉最后一次切换。
    _requestedPolicy = policy;
    await DownloadEngineBinding.setNetworkPolicy(
      networkType: nativeType,
      allowMobileData: allowMobileData,
      networkDisabled: disabled,
    );
  }

  /// 根据网络类型和用户偏好决策是否放行
  bool _shouldAllowDownload(NetworkType type) {
    return switch (type) {
      NetworkType.wifi => true,
      NetworkType.none => false,
      NetworkType.mobile => SettingsManager.instance.mobileNetworkEnabled ?? false,
    };
  }

  /// 用户偏好变更时重新评估（由 SettingsManager 调用）
  void reevaluate() {
    if (kIsWeb) return;
    unawaited(_syncDownloadPolicy());
  }

  bool get _isDesktop => Platform.isMacOS || Platform.isWindows || Platform.isLinux;
}
