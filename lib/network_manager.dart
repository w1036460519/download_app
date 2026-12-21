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

/// 网络管理器
///
/// 监听系统网络类型变更，结合用户偏好（[SettingsManager.mobileNetworkEnabled]）
/// 分开下发当前网络类型和移动网络开关。[allowed] 用于 App 侧判断。
///
/// 原生网络类型为无网络或未识别 0、WiFi 或有线 1、蜂窝 2。
///
/// 桌面平台（macOS/Windows/Linux）无蜂窝网络，直接放行不监听。
class NetworkManager {
  NetworkManager._();

  static NetworkManager? _instance;
  static NetworkManager get instance => _instance ??= NetworkManager._();

  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;

  /// 当前网络类型
  NetworkType _currentType = NetworkType.wifi;
  NetworkType get currentType => _currentType;

  ({int networkType, bool allowMobileData})? _requestedPolicy;
  int _policyVersion = 0;

  /// App 当前是否允许发起下载操作。
  bool _allowed = true;
  bool get allowed => _allowed;

  /// 初始化：检测初始网络状态并启动监听
  Future<void> initialize() async {
    // Web 控制的是远端服务，不应将浏览器网络状态作为下载策略。
    if (kIsWeb) return;
    if (_isDesktop) {
      LogManager.instance.i('[NETWORK] 桌面平台，跳过网络监听');
      return;
    }

    // 检测初始网络状态
    final results = await _connectivity.checkConnectivity();
    if (!identical(_instance, this)) return;
    await _onConnectivityChanged(results);
    if (!identical(_instance, this)) return;

    // 监听后续变更
    _subscription = _connectivity.onConnectivityChanged.listen(_onConnectivityChanged);

    LogManager.instance.i('[NETWORK] 网络管理器已启动 type=${_currentType.name}');
  }

  /// 销毁：取消监听
  void destroy() {
    _subscription?.cancel();
    _subscription = null;
    _instance = null;
  }

  /// 网络类型变更处理
  Future<void> _onConnectivityChanged(List<ConnectivityResult> results) {
    _currentType = _classify(results);
    return _syncDownloadPolicy();
  }

  Future<void> _syncDownloadPolicy() async {
    _allowed = _shouldAllowDownload(_currentType);
    final nativeType = switch (_currentType) {
      NetworkType.wifi => 1,
      NetworkType.mobile => 2,
      NetworkType.none => 0,
    };
    final allowMobileData = SettingsManager.instance.mobileNetworkEnabled ?? false;
    final policy = (networkType: nativeType, allowMobileData: allowMobileData);
    if (_requestedPolicy == policy) return;

    // 绑定层串行下发配置，先记录已请求值，避免 Wi-Fi → 蜂窝 → Wi-Fi 漏掉最后一次切换。
    _requestedPolicy = policy;
    final version = ++_policyVersion;
    final code = await DownloadEngineBinding.setNetworkPolicy(
      networkType: nativeType,
      allowMobileData: allowMobileData,
    );
    if (!identical(_instance, this) || version != _policyVersion) return;
    final details = 'type=${_currentType.name} network_type=$nativeType allow_mobile_data=$allowMobileData';
    if (code != 0) {
      _requestedPolicy = null;
      LogManager.instance.e('[NETWORK] 网络策略下发失败 $details code=$code');
      return;
    }
    LogManager.instance.i('[NETWORK] 网络策略已更新 $details allowed=$_allowed');
  }

  /// 将 connectivity_plus 结果分类为三态
  NetworkType _classify(List<ConnectivityResult> results) {
    // WiFi 优先（多连接场景）
    if (results.contains(ConnectivityResult.wifi) || results.contains(ConnectivityResult.ethernet)) {
      return NetworkType.wifi;
    }
    if (results.contains(ConnectivityResult.mobile)) {
      return NetworkType.mobile;
    }
    return NetworkType.none;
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
    if (kIsWeb || _isDesktop) return;
    unawaited(_syncDownloadPolicy());
  }

  bool get _isDesktop => Platform.isMacOS || Platform.isWindows || Platform.isLinux;
}
