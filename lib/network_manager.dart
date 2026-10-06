import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';

import 'engine/http/download_wrapper_binding.dart';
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
/// 决策是否放行下载流量，经原生闸门 [DownloadWrapperBinding.setNetworkType] 下发。
///
/// 决策逻辑：
/// - WiFi / 有线 → 放行（networkType=1）
/// - 蜂窝 → 用户已启用移动网络下载则放行（networkType=2），否则阻断（networkType=0）
/// - 无网络 → 阻断（networkType=0）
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

  /// 当前是否放行下载
  bool _allowed = true;
  bool get allowed => _allowed;

  /// 初始化：检测初始网络状态并启动监听
  Future<void> initialize() async {
    // 桌面平台无蜂窝网络，跳过监听
    if (_isDesktop) {
      LogManager.instance.i('[NETWORK] 桌面平台，跳过网络监听');
      return;
    }

    // 检测初始网络状态
    final results = await _connectivity.checkConnectivity();
    _onConnectivityChanged(results);

    // 监听后续变更
    _subscription = _connectivity.onConnectivityChanged.listen(
      _onConnectivityChanged,
    );

    LogManager.instance.i('[NETWORK] 网络管理器已启动 type=${_currentType.name}');
  }

  /// 销毁：取消监听
  void destroy() {
    _subscription?.cancel();
    _subscription = null;
    _instance = null;
  }

  /// 网络类型变更处理
  void _onConnectivityChanged(List<ConnectivityResult> results) {
    final newType = _classify(results);
    if (newType == _currentType) return;
    _currentType = newType;

    final shouldAllow = _shouldAllowDownload(newType);
    if (shouldAllow == _allowed) return;
    _allowed = shouldAllow;

    // 下发原生闸门：传递网络类型（0=无网络, 1=WiFi, 2=移动数据）
    DownloadWrapperBinding.setNetworkType(_toNativeType(newType, shouldAllow));
    LogManager.instance.i(
      '[NETWORK] 网络变更 type=${newType.name} allowed=$shouldAllow',
    );
  }

  /// 将 NetworkType 转换为原生层 network_type
  /// - 不允许下载时返回 0（无网络）
  /// - WiFi 返回 1
  /// - 移动数据返回 2
  int _toNativeType(NetworkType type, bool allowed) {
    if (!allowed) return 0;
    return switch (type) {
      NetworkType.wifi => 1,
      NetworkType.mobile => 2,
      NetworkType.none => 0,
    };
  }

  /// 将 connectivity_plus 结果分类为三态
  NetworkType _classify(List<ConnectivityResult> results) {
    // WiFi 优先（多连接场景）
    if (results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet)) {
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
      NetworkType.mobile =>
        SettingsManager.instance.mobileNetworkEnabled ?? false,
    };
  }

  /// 用户偏好变更时重新评估（由 SettingsManager 调用）
  void reevaluate() {
    if (_isDesktop) return;
    final shouldAllow = _shouldAllowDownload(_currentType);
    if (shouldAllow == _allowed) return;
    _allowed = shouldAllow;
    DownloadWrapperBinding.setNetworkType(
      _toNativeType(_currentType, shouldAllow),
    );
    LogManager.instance.i(
      '[NETWORK] 偏好变更重新评估 type=${_currentType.name} allowed=$shouldAllow',
    );
  }

  bool get _isDesktop =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;
}
