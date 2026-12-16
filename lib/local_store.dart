import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

final class LocalStore {
  LocalStore._(this._preferences);

  static final Future<LocalStore> instance = _initialize();

  static Future<LocalStore> _initialize() async {
    final store = LocalStore._(await SharedPreferences.getInstance());
    // 清理旧版的文件路径和标签缓存。
    for (final key in ['add_task_mobile_path', 'add_task_mobile_link_mode', 'add_task_mobile_source']) {
      if (store._preferences.containsKey(key)) await store._preferences.remove(key);
    }
    return store;
  }

  final SharedPreferences _preferences;

  /// 添加任务 链接缓存
  static const String addTaskMobileUrl = "add_task_mobile_url";

  String? getAddTaskMobileUrl() => _preferences.getString(addTaskMobileUrl);

  Future<bool> setAddTaskMobileUrl(String value) => _preferences.setString(addTaskMobileUrl, value);

  Future<bool> clearAddTaskMobileUrl() => _preferences.remove(addTaskMobileUrl);

  static const _mobileNetwork = 'mobile_network_enabled';

  bool? getMobileNetwork() => _preferences.getBool(_mobileNetwork);

  Future<bool> setMobileNetwork(bool value) => _preferences.setBool(_mobileNetwork, value);

  Future<bool> clearMobileNetwork() => _preferences.remove(_mobileNetwork);

  static const _browserFolders = 'desktop_browser_folders';

  Map<String, dynamic> getBrowserFolders() {
    final value = _preferences.getString(_browserFolders);
    return value == null ? {} : jsonDecode(value) as Map<String, dynamic>;
  }

  Future<bool> setBrowserFolders(Map<String, dynamic> value) =>
      _preferences.setString(_browserFolders, jsonEncode(value));

  static const _downloadLocations = 'download_locations_v2';

  Map<String, dynamic> getDownloadLocations() {
    final value = _preferences.getString(_downloadLocations);
    return value == null ? {} : jsonDecode(value) as Map<String, dynamic>;
  }

  Future<bool> setDownloadLocations(Map<String, dynamic> value) =>
      _preferences.setString(_downloadLocations, jsonEncode(value));

  static const _themeMode = 'theme_mode';

  String? getThemeMode() => _preferences.getString(_themeMode);

  Future<bool> setThemeMode(String value) => _preferences.setString(_themeMode, value);

  static const _nickname = 'nickname';

  String? getNickname() => _preferences.getString(_nickname);

  Future<bool> setNickname(String value) => _preferences.setString(_nickname, value);

  static const _clientId = 'client_id';

  String? getClientId() => _preferences.getString(_clientId);

  Future<bool> setClientId(String value) => _preferences.setString(_clientId, value);

  static const _autoPlayNextVideo = 'player_auto_play_next';

  bool getAutoPlayNextVideo() => _preferences.getBool(_autoPlayNextVideo) ?? true;

  Future<bool> setAutoPlayNextVideo(bool value) => _preferences.setBool(_autoPlayNextVideo, value);

  static const _notifyOnComplete = 'notify_on_complete';

  bool? getNotifyOnComplete() => _preferences.getBool(_notifyOnComplete);

  Future<bool> setNotifyOnComplete(bool value) => _preferences.setBool(_notifyOnComplete, value);

  static const _sortMode = 'task_sort_mode';

  String? getSortMode() => _preferences.getString(_sortMode);

  Future<bool> setSortMode(String value) => _preferences.setString(_sortMode, value);

  static const _sortAscending = 'task_sort_ascending';

  bool? getSortAscending() => _preferences.getBool(_sortAscending);

  Future<bool> setSortAscending(bool value) => _preferences.setBool(_sortAscending, value);

  static const String _trackers = 'bt_trackers';

  List<String>? getTrackers() => _preferences.getStringList(_trackers);

  Future<bool> setTrackers(List<String> value) => _preferences.setStringList(_trackers, value);

  // 旧版偏好可能以 double 保存整数。先读取原值，避免 getInt 强转导致启动失败。
  int? _readInt(String key) {
    final value = _preferences.get(key);
    if (value is int) return value;
    if (value is double && value.isFinite && value == value.toInt()) return value.toInt();
    return null;
  }

  static const _seedRatioLimit = 'seed_ratio_limit';

  int? getSeedRatioLimit() => _readInt(_seedRatioLimit);

  Future<bool> setSeedRatioLimit(int value) => _preferences.setInt(_seedRatioLimit, value);

  static const _uploadRateLimit = 'upload_rate_limit_kbps';

  int? getUploadRateLimit() => _readInt(_uploadRateLimit);

  Future<bool> setUploadRateLimit(int value) => _preferences.setInt(_uploadRateLimit, value);

  static const _seedingEnabled = 'seeding_enabled';

  bool? getSeedingEnabled() => _preferences.getBool(_seedingEnabled);

  Future<bool> setSeedingEnabled(bool value) => _preferences.setBool(_seedingEnabled, value);

  static const _btProxyType = 'bt_proxy_type';

  String? getBtProxyType() => _preferences.getString(_btProxyType);

  Future<bool> setBtProxyType(String value) => _preferences.setString(_btProxyType, value);

  static const _proxyEnabled = 'proxy_enabled';

  bool? getProxyEnabled() => _preferences.getBool(_proxyEnabled);

  Future<bool> setProxyEnabled(bool value) => _preferences.setBool(_proxyEnabled, value);

  static const _proxyHost = 'proxy_host';

  String? getProxyHost() => _preferences.getString(_proxyHost);

  Future<bool> setProxyHost(String value) => _preferences.setString(_proxyHost, value);

  static const _proxyPort = 'proxy_port';

  int? getProxyPort() => _readInt(_proxyPort);

  Future<bool> setProxyPort(int value) => _preferences.setInt(_proxyPort, value);

  static const _proxyAuthEnabled = 'proxy_auth_enabled';

  bool? getProxyAuthEnabled() => _preferences.getBool(_proxyAuthEnabled);

  Future<bool> setProxyAuthEnabled(bool value) => _preferences.setBool(_proxyAuthEnabled, value);

  static const _proxyUsername = 'proxy_username';

  String? getProxyUsername() => _preferences.getString(_proxyUsername);

  Future<bool> setProxyUsername(String value) => _preferences.setString(_proxyUsername, value);

  static const _proxyPassword = 'proxy_password';

  String? getProxyPassword() => _preferences.getString(_proxyPassword);

  Future<bool> setProxyPassword(String value) => _preferences.setString(_proxyPassword, value);
}
