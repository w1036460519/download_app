import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'utils/nickname_util.dart';
import 'network_manager.dart';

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
  static const String _keyNickname = 'nickname';
  static const String _keyClientId = 'client_id';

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
    // 偏好变更后重新评估下载闸门
    NetworkManager.instance.reevaluate();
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

  /// 终端唯一标识（UUID v4 去连字符，32 字符 hex；首次启动生成后持久化）
  String _clientId = '';
  String get clientId => _clientId;

  /// 用户昵称（首次启动随机生成动物昵称并持久化，此后保持不变）
  String _nickname = '';
  String get nickname => _nickname;
  set nickname(String value) {
    if (_nickname == value) return;
    _nickname = value;
    _prefs?.setString(_keyNickname, value);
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

    // 昵称为空视为首次启动，随机生成动物昵称并持久化
    _nickname = _prefs?.getString(_keyNickname) ?? '';
    if (_nickname.isEmpty) {
      _nickname = generateAnimalNickname();
      _prefs?.setString(_keyNickname, _nickname);
    }

    // 终端唯一标识：首次启动生成 UUID v4（去连字符，32 字符 hex）并持久化
    _clientId = _prefs?.getString(_keyClientId) ?? '';
    if (_clientId.isEmpty) {
      _clientId = const Uuid().v4().replaceAll('-', '');
      _prefs?.setString(_keyClientId, _clientId);
    }
  }

  // ========== 计算属性 ==========

  /// UI 展示用：用户配置路径优先，无配置时返回空字符串。
  ///
  /// 系统默认路径由 [resolveDownloadPath] 异步解析，同步 getter 无法直接返回。
  /// 调用方如需展示默认路径，应异步调用 [resolveDownloadPath] 并在初始化流程中刷新。
  String get effectiveDownloadPath {
    return _downloadPath;
  }

  /// 尝试确保目录可写，失败返回 false。
  Future<bool> _ensureWritable(String path) async {
    try {
      final dir = Directory(path);
      if (!dir.existsSync()) await dir.create(recursive: true);
      // 尝试写入临时文件验证可写性
      final testFile = File(p.join(path, '.write_test'));
      await testFile.writeAsString('');
      await testFile.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 解析最终可写下载目录。
  ///
  /// 按以下顺序尝试候选目录，第一个通过可写性验证的目录即被返回：
  /// 1. 系统下载目录（[getDownloadsDirectory]）
  /// 2. 应用外部私有目录（[getExternalStorageDirectory]）
  /// 3. 应用 Documents 目录（[getApplicationDocumentsDirectory]）
  /// 4. 应用 Support 目录（[getApplicationSupportDirectory]）
  ///
  /// 每个候选目录获取后都会创建目录并写入临时文件验证可写性。
  /// 若全部候选均失败则抛出异常。
  Future<String> resolveDownloadPath() async {
    final candidates = <Future<String?> Function()>[
      () async => (await getDownloadsDirectory())?.path,
      () async => (await getExternalStorageDirectory())?.path,
      () async => (await getApplicationDocumentsDirectory()).path,
      () async => (await getApplicationSupportDirectory()).path,
    ];

    for (final candidate in candidates) {
      try {
        final path = await candidate();
        if (path != null && path.isNotEmpty && await _ensureWritable(path)) {
          return path;
        }
      } catch (e) {
        debugPrint('[DEBUG] 下载目录候选失败: $e');
      }
    }

    throw StateError('无法获取可写下载目录');
  }

  /// 检查下载路径并返回最终可用路径。
  ///
  /// 优先使用用户自定义路径；未配置或不可写时，调用 [resolveDownloadPath]
  /// 按优先级解析系统可写目录。
  Future<(bool, String?)> checkAndResolveDownloadPath(
    BuildContext context,
  ) async {
    // 1. 用户自定义路径
    final configured = _downloadPath.trim();
    if (configured.isNotEmpty && await _ensureWritable(configured)) {
      return (true, configured);
    }

    // 2. 按优先级解析系统可写目录
    try {
      return (true, await resolveDownloadPath());
    } catch (e) {
      debugPrint('[ERROR] 解析下载目录失败: $e');
      return (false, null);
    }
  }

  /// 通用信息弹窗
  Future<void> showInfoDialog(
    BuildContext context, {
    required String title,
    required String content,
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  /// 是否为桌面平台
  bool get isDesktop =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  /// 是否为移动平台
  bool get isMobile => Platform.isAndroid || Platform.isIOS;
}
