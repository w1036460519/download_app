import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../local_store.dart';

import '../log_manager.dart';
import '../settings_manager.dart';
import '../task_status.dart';
import 'download_wrapper_binding.dart';

enum BtProxyType {
  none('关闭'),
  socks5('SOCKS5 代理'),
  http('HTTP 代理');

  const BtProxyType(this.label);
  final String label;

  bool get supportsCredentials => this == socks5 || this == http;
}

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

  /// 设置变更合并窗口：滑动条连续拖动只在停手后下发一次
  static const Duration _debounce = Duration(milliseconds: 400);

  // ========== SharedPreferences 键名 ==========

  // ========== 内部状态 ==========

  LocalStore? _prefs;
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
    _prefs?.setMaxConcurrent(clamped);
    _scheduleApply();
  }

  /// 限速开关
  bool _speedLimitEnabled = false;
  bool get speedLimitEnabled => _speedLimitEnabled;
  set speedLimitEnabled(bool value) {
    if (_speedLimitEnabled == value) return;
    _speedLimitEnabled = value;
    _prefs?.setSpeedLimitEnabled(value);
    _scheduleApply();
  }

  /// 全局下载限速（KB/s）；0 = 不限速
  // libtorrent 的下载速率参数使用有符号 32 位整数，单位为 B/s。
  static const int maxDownloadRateKbps = 0x7fffffff ~/ 1024;
  int _downloadRateLimitKbps = 0;
  int get downloadRateLimitKbps => _downloadRateLimitKbps;
  set downloadRateLimitKbps(int value) {
    final clamped = value.clamp(0, maxDownloadRateKbps);
    if (_downloadRateLimitKbps == clamped) return;
    _downloadRateLimitKbps = clamped;
    _prefs?.setDownloadRateLimit(clamped);
    _scheduleApply();
  }

  /// 全局上传限速（KB/s，仅 BT 做种生效）；0 = 不限速
  int _uploadRateLimitKbps = 0;
  int get uploadRateLimitKbps => _uploadRateLimitKbps;
  set uploadRateLimitKbps(int value) {
    final clamped = value < 0 ? 0 : value;
    if (_uploadRateLimitKbps == clamped) return;
    _uploadRateLimitKbps = clamped;
    _prefs?.setUploadRateLimit(clamped);
    _scheduleApply();
  }

  /// BT 做种分享倍率固定为 3 倍。
  double get seedRatioLimit => 3;

  /// 是否启用做种（分享）
  bool _seedingEnabled = true;
  bool get seedingEnabled => _seedingEnabled;
  set seedingEnabled(bool value) {
    if (_seedingEnabled == value) return;
    _seedingEnabled = value;
    _prefs?.setSeedingEnabled(value);
    _scheduleApply();
  }

  BtProxyType _btProxyType = BtProxyType.none;
  BtProxyType get btProxyType => _btProxyType;

  void saveBtProxy(BtProxyType type, String host, int port, String username, String password) {
    _btProxyType = type;
    _prefs?.setBtProxyType(type.name);
    proxyEnabled = type == BtProxyType.http;
    proxyHost = host;
    proxyPort = port;
    proxyAuthEnabled = type.supportsCredentials && (username.isNotEmpty || password.isNotEmpty);
    proxyUsername = username;
    proxyPassword = password;
    _scheduleApply();
  }

  /// 代理开关
  bool _proxyEnabled = false;
  bool get proxyEnabled => _proxyEnabled;
  set proxyEnabled(bool value) {
    if (_proxyEnabled == value) return;
    _proxyEnabled = value;
    _prefs?.setProxyEnabled(value);
    _scheduleApply();
  }

  /// 代理服务器地址
  String _proxyHost = '';
  String get proxyHost => _proxyHost;
  set proxyHost(String value) {
    if (_proxyHost == value) return;
    _proxyHost = value;
    _prefs?.setProxyHost(value);
    _scheduleApply();
  }

  /// 代理端口（0 = 不使用）
  int _proxyPort = 0;
  int get proxyPort => _proxyPort;
  set proxyPort(int value) {
    if (_proxyPort == value) return;
    _proxyPort = value;
    _prefs?.setProxyPort(value);
    _scheduleApply();
  }

  /// 代理认证开关
  bool _proxyAuthEnabled = false;
  bool get proxyAuthEnabled => _proxyAuthEnabled;
  set proxyAuthEnabled(bool value) {
    if (_proxyAuthEnabled == value) return;
    _proxyAuthEnabled = value;
    _prefs?.setProxyAuthEnabled(value);
    _scheduleApply();
  }

  /// 代理认证用户名
  String _proxyUsername = '';
  String get proxyUsername => _proxyUsername;
  set proxyUsername(String value) {
    if (_proxyUsername == value) return;
    _proxyUsername = value;
    _prefs?.setProxyUsername(value);
    _scheduleApply();
  }

  /// 代理认证密码
  String _proxyPassword = '';
  String get proxyPassword => _proxyPassword;
  set proxyPassword(String value) {
    if (_proxyPassword == value) return;
    _proxyPassword = value;
    _prefs?.setProxyPassword(value);
    _scheduleApply();
  }

  List<String> _trackers = const [];
  List<String> get trackers => _trackers;

  Future<void> saveTrackers(List<String> trackers) async {
    final List<String> updated = List<String>.unmodifiable(trackers);
    if (listEquals(_trackers, updated)) return;
    final LocalStore store = await LocalStore.instance;
    if (!await store.setTrackers(updated)) throw StateError('无法保存 Tracker 设置');
    _trackers = updated;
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
      (_btProxyType.supportsCredentials && _proxyAuthEnabled && _proxyUsername.isNotEmpty) ? _proxyUsername : null;

  /// 代理认证密码：未启用认证时返回 null。
  String? get effectiveProxyPassword =>
      (_btProxyType.supportsCredentials && _proxyAuthEnabled && _proxyPassword.isNotEmpty) ? _proxyPassword : null;

  // ========== 初始化 ==========

  /// 初始化：获取工作目录 + 加载持久化配置值
  Future<void> initialize() async {
    _prefs = await LocalStore.instance;

    // 获取引擎工作目录
    final Directory appSupportDir = await SettingsManager.instance.resolveApplicationSupport();
    final Directory dir = await Directory(p.join(appSupportDir.path, 'data')).create(recursive: true);
    _workDir = dir.path;

    // 从 SharedPreferences 加载配置
    _trackers = List<String>.unmodifiable(_prefs?.getTrackers() ?? const <String>[]);
    _maxConcurrentDownloads = _prefs?.getMaxConcurrent() ?? 5;
    _speedLimitEnabled = _prefs?.getSpeedLimitEnabled() ?? false;
    _downloadRateLimitKbps = (_prefs?.getDownloadRateLimit() ?? 0).clamp(0, maxDownloadRateKbps);
    _uploadRateLimitKbps = _prefs?.getUploadRateLimit() ?? 0;
    _seedingEnabled = _prefs?.getSeedingEnabled() ?? true;
    _proxyEnabled = _prefs?.getProxyEnabled() ?? false;
    final String? storedProxyType = _prefs?.getBtProxyType();
    _btProxyType = BtProxyType.values.firstWhere(
      (type) => type.name == storedProxyType,
      orElse: () => _proxyEnabled ? BtProxyType.http : BtProxyType.none,
    );
    _proxyHost = _prefs?.getProxyHost() ?? '';
    _proxyPort = _prefs?.getProxyPort() ?? 0;
    _proxyAuthEnabled = _prefs?.getProxyAuthEnabled() ?? false;
    _proxyUsername = _prefs?.getProxyUsername() ?? '';
    _proxyPassword = _prefs?.getProxyPassword() ?? '';
  }

  // ========== 防抖下发 ==========

  /// 防抖调度：取消前一次待执行的 apply，400ms 后统一批量下发
  void _scheduleApply() {
    _pending?.cancel();
    _pending = Timer(_debounce, () {
      final int result = apply();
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

    final int result = DownloadWrapperBinding.setConfig(
      clientId: SettingsManager.instance.clientId,
      defaultParts: _defaultParts,
      maxRetries: _maxRetries,
      maxConcurrentDownloads: _maxConcurrentDownloads,
      logLevel: const bool.fromEnvironment('DOWNLOAD_PROGRESS_TRACE') ? DwLogLevel.debug : DwLogLevel.info,
      proxy: proxyUrl,
      proxyUsername: effectiveProxyUsername,
      proxyPassword: effectiveProxyPassword,
      btProxyType: _btProxyType.name,
      btProxyHost: _proxyHost,
      btProxyPort: _proxyPort,
      trackers: _trackers,
      downloadRateLimit: downloadRateLimit,
      uploadRateLimit: uploadRateLimit,
      seedRatioLimit: seedRatioLimit,
      workDir: _workDir,
      savePath: SettingsManager.instance.effectiveDownloadPath,
      pathReplacements: SettingsManager.instance.pathReplacements,
    );
    if (result != 0) {
      LogManager.instance.e('引擎配置下发失败: code=$result');
    }
    return result;
  }
}
