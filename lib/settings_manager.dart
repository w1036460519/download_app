import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 主题模式
///
/// | 值 | 枚举   | 说明     |
/// |----|--------|----------|
/// | 0  | system | 跟随系统 |
/// | 1  | light  | 亮色模式 |
/// | 2  | dark   | 暗色模式 |
enum AppThemeMode {
  /// 跟随系统主题
  system(0, '跟随系统'),

  /// 亮色模式
  light(1, '亮色模式'),

  /// 暗色模式
  dark(2, '暗色模式');

  final int value;
  final String description;
  const AppThemeMode(this.value, this.description);

  /// 从字符串解析
  static AppThemeMode fromString(String value) {
    return AppThemeMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => AppThemeMode.system,
    );
  }
}

/// 移动端下载位置
///
/// | 值 | 枚举      | 说明             |
/// |----|-----------|------------------|
/// | 0  | documents | 应用文档目录   |
/// | 1  | downloads | 系统下载目录   |
enum MobileDownloadLocation {
  /// 应用文档目录（getApplicationDocumentsDirectory，无需额外权限）
  documents(0, '默认位置'),

  /// 系统下载目录（getDownloadsDirectory，Android 需要存储权限）
  downloads(1, '下载目录');

  final int value;
  final String description;
  const MobileDownloadLocation(this.value, this.description);

  /// 显示名称
  String get label => description;

  /// 从字符串解析
  static MobileDownloadLocation fromString(String value) {
    return MobileDownloadLocation.values.firstWhere(
      (e) => e.name == value,
      orElse: () => MobileDownloadLocation.documents,
    );
  }
}

/// 设置管理器
///
/// 使用 shared_preferences 持久化应用全局配置。
/// 继承 ChangeNotifier，设置变更后自动通知监听方。
///
/// 使用方式：
/// ```dart
/// await SettingsManager.instance.initialize();
/// SettingsManager.instance.maxConcurrentDownloads = 3;
/// ```
class SettingsManager extends ChangeNotifier {
  SettingsManager._();

  static SettingsManager? _instance;

  static SettingsManager get instance => _instance ??= SettingsManager._();

  SharedPreferences? _prefs;

  // ========== 配置键名 ==========

  static const String _keyMaxConcurrent = 'max_concurrent_downloads';
  static const String _keyMobileNetwork = 'mobile_network_enabled';
  static const String _keyDownloadPath = 'download_path';
  static const String _keyProxyEnabled = 'proxy_enabled';
  static const String _keyProxyHost = 'proxy_host';
  static const String _keyProxyPort = 'proxy_port';
  static const String _keyProxyAuthEnabled = 'proxy_auth_enabled';
  static const String _keyProxyUsername = 'proxy_username';
  static const String _keyProxyPassword = 'proxy_password';
  static const String _keyThemeMode = 'theme_mode';
  static const String _keyMobileDownloadLocation = 'mobile_download_location';

  // ========== 配置项 ==========

  /// 并发下载数（1-10，默认5）
  int _maxConcurrentDownloads = 5;
  int get maxConcurrentDownloads => _maxConcurrentDownloads;
  set maxConcurrentDownloads(int value) {
    final clamped = value.clamp(1, 10);
    if (_maxConcurrentDownloads == clamped) return;
    _maxConcurrentDownloads = clamped;
    _prefs?.setInt(_keyMaxConcurrent, clamped);
    notifyListeners();
  }

  /// 移动网络策略（null = 未配置）
  bool? _mobileNetworkEnabled;
  bool? get mobileNetworkEnabled => _mobileNetworkEnabled;
  set mobileNetworkEnabled(bool? value) {
    if (_mobileNetworkEnabled == value) return;
    _mobileNetworkEnabled = value;
    if (value != null) {
      _prefs?.setBool(_keyMobileNetwork, value);
    } else {
      _prefs?.remove(_keyMobileNetwork);
    }
    notifyListeners();
  }

  /// 下载路径（空字符串 = 平台默认路径）
  String _downloadPath = '';
  String get downloadPath => _downloadPath;
  set downloadPath(String value) {
    if (_downloadPath == value) return;
    _downloadPath = value;
    _prefs?.setString(_keyDownloadPath, value);
    notifyListeners();
  }

  /// 代理开关
  bool _proxyEnabled = false;
  bool get proxyEnabled => _proxyEnabled;
  set proxyEnabled(bool value) {
    if (_proxyEnabled == value) return;
    _proxyEnabled = value;
    _prefs?.setBool(_keyProxyEnabled, value);
    notifyListeners();
  }

  /// 代理服务器地址
  String _proxyHost = '';
  String get proxyHost => _proxyHost;
  set proxyHost(String value) {
    if (_proxyHost == value) return;
    _proxyHost = value;
    _prefs?.setString(_keyProxyHost, value);
    notifyListeners();
  }

  /// 代理端口（0 = 不使用）
  int _proxyPort = 0;
  int get proxyPort => _proxyPort;
  set proxyPort(int value) {
    if (_proxyPort == value) return;
    _proxyPort = value;
    _prefs?.setInt(_keyProxyPort, value);
    notifyListeners();
  }

  /// 代理认证开关
  bool _proxyAuthEnabled = false;
  bool get proxyAuthEnabled => _proxyAuthEnabled;
  set proxyAuthEnabled(bool value) {
    if (_proxyAuthEnabled == value) return;
    _proxyAuthEnabled = value;
    _prefs?.setBool(_keyProxyAuthEnabled, value);
    notifyListeners();
  }

  /// 代理认证用户名
  String _proxyUsername = '';
  String get proxyUsername => _proxyUsername;
  set proxyUsername(String value) {
    if (_proxyUsername == value) return;
    _proxyUsername = value;
    _prefs?.setString(_keyProxyUsername, value);
    notifyListeners();
  }

  /// 代理认证密码
  String _proxyPassword = '';
  String get proxyPassword => _proxyPassword;
  set proxyPassword(String value) {
    if (_proxyPassword == value) return;
    _proxyPassword = value;
    _prefs?.setString(_keyProxyPassword, value);
    notifyListeners();
  }

  /// 主题模式
  AppThemeMode _themeMode = AppThemeMode.system;
  AppThemeMode get themeMode => _themeMode;
  set themeMode(AppThemeMode value) {
    if (_themeMode == value) return;
    _themeMode = value;
    _prefs?.setString(_keyThemeMode, value.name);
    notifyListeners();
  }

  /// 移动端下载位置（默认 documents）
  MobileDownloadLocation _mobileDownloadLocation =
      MobileDownloadLocation.documents;
  MobileDownloadLocation get mobileDownloadLocation => _mobileDownloadLocation;
  set mobileDownloadLocation(MobileDownloadLocation value) {
    if (_mobileDownloadLocation == value) return;
    _mobileDownloadLocation = value;
    _prefs?.setString(_keyMobileDownloadLocation, value.name);
    notifyListeners();
  }

  // ========== 初始化 ==========

  /// 从 shared_preferences 加载所有配置
  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();

    _maxConcurrentDownloads = _prefs?.getInt(_keyMaxConcurrent) ?? 5;
    _mobileNetworkEnabled = _prefs?.getBool(_keyMobileNetwork);
    _downloadPath = _prefs?.getString(_keyDownloadPath) ?? '';
    _proxyEnabled = _prefs?.getBool(_keyProxyEnabled) ?? false;
    _proxyHost = _prefs?.getString(_keyProxyHost) ?? '';
    _proxyPort = _prefs?.getInt(_keyProxyPort) ?? 0;
    _proxyAuthEnabled = _prefs?.getBool(_keyProxyAuthEnabled) ?? false;
    _proxyUsername = _prefs?.getString(_keyProxyUsername) ?? '';
    _proxyPassword = _prefs?.getString(_keyProxyPassword) ?? '';
    _themeMode = AppThemeMode.fromString(
      _prefs?.getString(_keyThemeMode) ?? 'system',
    );
    _mobileDownloadLocation = MobileDownloadLocation.fromString(
      _prefs?.getString(_keyMobileDownloadLocation) ?? 'documents',
    );
  }

  // ========== 计算属性 ==========

  /// 解析下载路径：配置值优先，否则返回平台默认路径
  String get effectiveDownloadPath {
    if (_downloadPath.isNotEmpty) return _downloadPath;

    if (kIsWeb) return '';

    if (Platform.isMacOS || Platform.isLinux) {
      return '${Platform.environment['HOME']}/Downloads';
    }
    if (Platform.isWindows) {
      final userProfile = Platform.environment['USERPROFILE'] ?? '';
      return '$userProfile\\Downloads';
    }
    if (Platform.isAndroid || Platform.isIOS) {
      return ''; // 移动端由 mobileDownloadLocation 决定，见 getMobileDownloadPath
    }
    return '';
  }

  /// 获取移动端下载路径（异步，需要调用 path_provider）
  ///
  /// 根据 [mobileDownloadLocation] 返回对应目录：
  /// - [MobileDownloadLocation.documents] → getApplicationDocumentsDirectory
  /// - [MobileDownloadLocation.downloads] → getDownloadsDirectory
  Future<String?> getMobileDownloadPath() async {
    switch (_mobileDownloadLocation) {
      case MobileDownloadLocation.documents:
        final dir = await getApplicationDocumentsDirectory();
        return dir.path;
      case MobileDownloadLocation.downloads:
        final dir = await getDownloadsDirectory();
        return dir?.path;
    }
  }

  /// 是否为桌面平台
  bool get isDesktop =>
      !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

  /// 是否为移动平台
  bool get isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);
}
