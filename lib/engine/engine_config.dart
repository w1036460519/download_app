import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../log_manager.dart';
import '../settings_manager.dart';
import '../task_status.dart';
import 'default_trackers.dart';
import 'download_wrapper_binding.dart';

/// 引擎配置管理器
///
/// 继承 ChangeNotifier，持有所有引擎相关配置字段并自行持久化。
/// setter 变更后经 400ms 防抖自动下发到 wrapper，设置页 UI 直接绑定本对象，
/// 组件变更 → setter → 自动下发，无需定时轮询维护。
///
/// 与 [SettingsManager] 的职责边界：
/// - EngineConfig：引擎运行参数（限速、并发、代理、做种），变更需下发 wrapper。
/// - SettingsManager：应用级设置（主题、路径、排序、通知），不涉及引擎交互。
class EngineConfig extends ChangeNotifier {
  EngineConfig._();

  static EngineConfig? _instance;
  static EngineConfig get instance => _instance ??= EngineConfig._();

  // ========== 引擎内部常量（非用户配置） ==========

  /// 单连接分片数
  static const int _defaultParts = 4;

  /// 单分片最大重试次数
  static const int _maxRetries = 10;

  /// 进度回调节拍（毫秒）
  static const int _statusIntervalMs = 1000;

  /// 设置变更合并窗口：滑动条连续拖动只在停手后下发一次
  static const Duration _debounce = Duration(milliseconds: 400);

  // ========== SharedPreferences 键名 ==========

  static const String _keyMaxConcurrent = 'max_concurrent_downloads';
  static const String _keySpeedLimitEnabled = 'speed_limit_enabled';
  static const String _keyDownloadRateLimit = 'download_rate_limit_kbps';
  static const String _keyUploadRateLimit = 'upload_rate_limit_kbps';
  static const String _keySeedRatioLimit = 'seed_ratio_limit';
  static const String _keySeedingEnabled = 'seeding_enabled';
  static const String _keyProxyEnabled = 'proxy_enabled';
  static const String _keyProxyHost = 'proxy_host';
  static const String _keyProxyPort = 'proxy_port';
  static const String _keyProxyAuthEnabled = 'proxy_auth_enabled';
  static const String _keyProxyUsername = 'proxy_username';
  static const String _keyProxyPassword = 'proxy_password';

  // ========== 内部状态 ==========

  SharedPreferences? _prefs;
  Timer? _pending;

  /// 引擎工作目录（数据库、临时文件等）
  String? _workDir;

  // ========== 配置字段 ==========

  /// 并发下载数（1-10，默认 5）
  int _maxConcurrentDownloads = 5;
  int get maxConcurrentDownloads => _maxConcurrentDownloads;
  set maxConcurrentDownloads(int value) {
    final clamped = value.clamp(1, 10);
    if (_maxConcurrentDownloads == clamped) return;
    _maxConcurrentDownloads = clamped;
    _prefs?.setInt(_keyMaxConcurrent, clamped);
    _scheduleApply();
  }

  /// 限速开关
  bool _speedLimitEnabled = false;
  bool get speedLimitEnabled => _speedLimitEnabled;
  set speedLimitEnabled(bool value) {
    if (_speedLimitEnabled == value) return;
    _speedLimitEnabled = value;
    _prefs?.setBool(_keySpeedLimitEnabled, value);
    _scheduleApply();
  }

  /// 全局下载限速（KB/s）；0 = 不限速
  int _downloadRateLimitKbps = 0;
  int get downloadRateLimitKbps => _downloadRateLimitKbps;
  set downloadRateLimitKbps(int value) {
    final clamped = value < 0 ? 0 : value;
    if (_downloadRateLimitKbps == clamped) return;
    _downloadRateLimitKbps = clamped;
    _prefs?.setInt(_keyDownloadRateLimit, clamped);
    _scheduleApply();
  }

  /// 全局上传限速（KB/s，仅 BT 做种生效）；0 = 不限速
  int _uploadRateLimitKbps = 0;
  int get uploadRateLimitKbps => _uploadRateLimitKbps;
  set uploadRateLimitKbps(int value) {
    final clamped = value < 0 ? 0 : value;
    if (_uploadRateLimitKbps == clamped) return;
    _uploadRateLimitKbps = clamped;
    _prefs?.setInt(_keyUploadRateLimit, clamped);
    _scheduleApply();
  }

  /// BT 做种分享率上限（上传量 / 下载量）
  ///
  /// 0 = 库内默认 3.0，负值 = 永久做种。当前 UI 固定显示 3 倍只读。
  double _seedRatioLimit = 0;
  double get seedRatioLimit => _seedRatioLimit;
  set seedRatioLimit(double value) {
    if (_seedRatioLimit == value) return;
    _seedRatioLimit = value;
    _prefs?.setDouble(_keySeedRatioLimit, value);
    _scheduleApply();
  }

  /// 是否启用做种（分享）
  bool _seedingEnabled = true;
  bool get seedingEnabled => _seedingEnabled;
  set seedingEnabled(bool value) {
    if (_seedingEnabled == value) return;
    _seedingEnabled = value;
    _prefs?.setBool(_keySeedingEnabled, value);
    _scheduleApply();
  }

  /// 代理开关
  bool _proxyEnabled = false;
  bool get proxyEnabled => _proxyEnabled;
  set proxyEnabled(bool value) {
    if (_proxyEnabled == value) return;
    _proxyEnabled = value;
    _prefs?.setBool(_keyProxyEnabled, value);
    _scheduleApply();
  }

  /// 代理服务器地址
  String _proxyHost = '';
  String get proxyHost => _proxyHost;
  set proxyHost(String value) {
    if (_proxyHost == value) return;
    _proxyHost = value;
    _prefs?.setString(_keyProxyHost, value);
    _scheduleApply();
  }

  /// 代理端口（0 = 不使用）
  int _proxyPort = 0;
  int get proxyPort => _proxyPort;
  set proxyPort(int value) {
    if (_proxyPort == value) return;
    _proxyPort = value;
    _prefs?.setInt(_keyProxyPort, value);
    _scheduleApply();
  }

  /// 代理认证开关
  bool _proxyAuthEnabled = false;
  bool get proxyAuthEnabled => _proxyAuthEnabled;
  set proxyAuthEnabled(bool value) {
    if (_proxyAuthEnabled == value) return;
    _proxyAuthEnabled = value;
    _prefs?.setBool(_keyProxyAuthEnabled, value);
    _scheduleApply();
  }

  /// 代理认证用户名
  String _proxyUsername = '';
  String get proxyUsername => _proxyUsername;
  set proxyUsername(String value) {
    if (_proxyUsername == value) return;
    _proxyUsername = value;
    _prefs?.setString(_keyProxyUsername, value);
    _scheduleApply();
  }

  /// 代理认证密码
  String _proxyPassword = '';
  String get proxyPassword => _proxyPassword;
  set proxyPassword(String value) {
    if (_proxyPassword == value) return;
    _proxyPassword = value;
    _prefs?.setString(_keyProxyPassword, value);
    _scheduleApply();
  }

  // ========== 计算属性 ==========

  /// 代理地址：`host:port`，未启用或配置不完整时返回 null。
  ///
  /// libcurl 接受不带 scheme 的 `host:port` 形式，默认按 HTTP 代理处理。
  String? get proxyUrl {
    if (!_proxyEnabled) return null;
    final host = _proxyHost.trim();
    if (host.isEmpty || _proxyPort <= 0) return null;
    return '$host:$_proxyPort';
  }

  /// 代理认证用户名：未启用认证时返回 null。
  String? get effectiveProxyUsername =>
      (_proxyEnabled && _proxyAuthEnabled && _proxyUsername.isNotEmpty) ? _proxyUsername : null;

  /// 代理认证密码：未启用认证时返回 null。
  String? get effectiveProxyPassword =>
      (_proxyEnabled && _proxyAuthEnabled && _proxyPassword.isNotEmpty) ? _proxyPassword : null;

  // ========== 初始化 ==========

  /// 初始化：获取工作目录 + 加载持久化配置值
  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();

    // 获取引擎工作目录
    final appSupportDir = await getApplicationSupportDirectory();
    _workDir = appSupportDir.path;
    final dir = Directory(_workDir!);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    // 从 SharedPreferences 加载配置
    _maxConcurrentDownloads = _prefs?.getInt(_keyMaxConcurrent) ?? 5;
    _speedLimitEnabled = _prefs?.getBool(_keySpeedLimitEnabled) ?? false;
    _downloadRateLimitKbps = _prefs?.getInt(_keyDownloadRateLimit) ?? 0;
    _uploadRateLimitKbps = _prefs?.getInt(_keyUploadRateLimit) ?? 0;
    _seedRatioLimit = _prefs?.getDouble(_keySeedRatioLimit) ?? 0;
    _seedingEnabled = _prefs?.getBool(_keySeedingEnabled) ?? true;
    _proxyEnabled = _prefs?.getBool(_keyProxyEnabled) ?? false;
    _proxyHost = _prefs?.getString(_keyProxyHost) ?? '';
    _proxyPort = _prefs?.getInt(_keyProxyPort) ?? 0;
    _proxyAuthEnabled = _prefs?.getBool(_keyProxyAuthEnabled) ?? false;
    _proxyUsername = _prefs?.getString(_keyProxyUsername) ?? '';
    _proxyPassword = _prefs?.getString(_keyProxyPassword) ?? '';
  }

  // ========== 防抖下发 ==========

  /// 防抖调度：取消前一次待执行的 apply，400ms 后统一批量下发
  void _scheduleApply() {
    _pending?.cancel();
    _pending = Timer(_debounce, () {
      final result = apply();
      if (result != 0) {
        LogManager.instance.e('引擎配置热更新失败: code=$result');
      } else {
        LogManager.instance.i('[OK] 引擎配置已热更新');
      }
    });
    notifyListeners();
  }

  /// 组装当前设置并下发到引擎
  ///
  /// @return 0=成功，非 0=库内返回的错误码。
  int apply() {
    // 限速在设置层以 KB/s 存储，C 层统一为 B/s。
    final downloadRateLimit = _downloadRateLimitKbps > 0 ? _downloadRateLimitKbps * 1024 : 0;
    final uploadRateLimit = _uploadRateLimitKbps > 0 ? _uploadRateLimitKbps * 1024 : 0;

    final result = DownloadWrapperBinding.setConfig(
      clientId: SettingsManager.instance.clientId,
      defaultParts: _defaultParts,
      maxRetries: _maxRetries,
      maxConcurrentDownloads: _maxConcurrentDownloads,
      logLevel: DwLogLevel.info,
      statusCallbackIntervalMs: _statusIntervalMs,
      proxy: proxyUrl,
      proxyUsername: effectiveProxyUsername,
      proxyPassword: effectiveProxyPassword,
      trackers: kDefaultTrackers,
      downloadRateLimit: downloadRateLimit,
      uploadRateLimit: uploadRateLimit,
      seedRatioLimit: _seedRatioLimit,
      workDir: _workDir,
      savePath: SettingsManager.instance.effectiveDownloadPath,
    );
    if (result != 0) {
      LogManager.instance.e('引擎配置下发失败: code=$result');
    }
    return result;
  }
}
