import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:file_selector/file_selector.dart';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'local_store.dart';

import 'package:uuid/uuid.dart';

import 'utils/nickname_util.dart';
import 'log_manager.dart';
import 'network_manager.dart';

enum _DirectorySource { macosBookmark, windowsToken, linuxPortal, directPath }

class _DownloadLocation {
  const _DownloadLocation(this.source, this.path, [this.credential]);

  factory _DownloadLocation.fromJson(Map<String, dynamic> json) => _DownloadLocation(
    _DirectorySource.values.byName(json['source'] as String),
    json['path'] as String,
    json['credential'] as String?,
  );

  final _DirectorySource source;
  final String path;
  final String? credential;

  Map<String, dynamic> toJson() => {
    'source': source.name,
    'path': path,
    if (credential != null) 'credential': credential,
  };
}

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
    return AppThemeMode.values.firstWhere((e) => e.name == value, orElse: () => AppThemeMode.system);
  }
}

/// 任务列表排序维度
///
/// 与升降序开关（[SettingsManager.sortAscending]）组合使用；
/// 排序在展示层现算，不改变 TaskManager 内部的创建时间序。
enum TaskSortMode {
  /// 添加时间
  addedTime(0, '添加时间'),

  /// 任务名称
  name(1, '名称'),

  /// 文件总大小
  size(2, '大小'),

  /// 下载进度
  progress(3, '进度'),

  /// 当前速度
  speed(4, '速度'),

  /// 任务状态
  status(5, '状态');

  final int value;
  final String description;
  const TaskSortMode(this.value, this.description);

  /// 从持久化的名称解析，未识别时回退到 [addedTime]
  static TaskSortMode fromString(String value) {
    return TaskSortMode.values.firstWhere((e) => e.name == value, orElse: () => TaskSortMode.addedTime);
  }
}

/// 限制立即生效，放宽权限必须先保存。按键串行写入，迟到的结果不能覆盖新意图。
class _NetworkSetting<T> {
  _NetworkSetting(this.value);
  T value;
  bool failed = false;
  Future<bool>? _pending;

  Future<bool> save(
    T next, {
    required bool restrictive,
    required Future<bool> Function()? write,
    required VoidCallback notify,
  }) {
    if (_pending == null && !failed && next == value) return Future.value(true);
    if (write == null) {
      value = next;
      notify();
      return Future.value(true);
    }
    final previous = _pending;
    late final Future<bool> result;
    result = (previous ?? Future.value(true)).then((_) async {
      if (_pending != result) return false;
      var saved = false;
      try {
        saved = await write();
      } catch (error) {
        LogManager.instance.e('[NETWORK] 保存网络偏好失败 type=${error.runtimeType}');
      }
      if (_pending != result) return false;
      _pending = null;
      failed = !saved;
      if (saved) value = next;
      notify();
      return saved;
    });
    _pending = result;
    if (restrictive) {
      value = next;
      notify();
    }
    return result;
  }
}

/// 设置管理器
///
/// 使用 shared_preferences 持久化应用全局配置。
/// 继承 ChangeNotifier，设置变更后自动通知监听方。
///
/// 使用方式：
/// ```dart
/// ```
class SettingsManager extends ChangeNotifier {
  SettingsManager._();

  static SettingsManager? _instance;

  static SettingsManager get instance => _instance ??= SettingsManager._();

  LocalStore? _prefs;

  // ========== 配置键名 ==========

  // ========== 配置项 ==========

  /// 用户禁网优先于系统联网通知，保留各任务自身的暂停状态。
  final _networkDisabled = _NetworkSetting(false);
  bool get networkDisabled => _networkDisabled.value;
  set networkDisabled(bool value) {
    final store = _prefs;
    unawaited(
      _networkDisabled.save(
        value,
        restrictive: value,
        write: store == null ? null : () => store.setNetworkDisabled(value),
        notify: _networkChanged,
      ),
    );
  }

  /// 移动网络策略（null = 未配置）
  final _mobileNetworkEnabled = _NetworkSetting<bool?>(null);
  bool? get mobileNetworkEnabled => _mobileNetworkEnabled.value;
  set mobileNetworkEnabled(bool? value) => unawaited(saveMobileNetwork(value));

  Future<bool> saveMobileNetwork(bool? value) {
    final store = _prefs;
    return _mobileNetworkEnabled.save(
      value,
      restrictive: value != true,
      write: store == null ? null : () => value == null ? store.clearMobileNetwork() : store.setMobileNetwork(value),
      notify: _networkChanged,
    );
  }

  bool get networkSaveFailed => _networkDisabled.failed || _mobileNetworkEnabled.failed;

  void _networkChanged() {
    NetworkManager.instance.reevaluate();
    notifyListeners();
  }

  /// 下载路径（空字符串 = 平台默认路径）
  String _downloadPath = '';

  String get downloadPath => _downloadPath;
  static const MethodChannel _directoryChannel = MethodChannel('leopard/storage');
  // 授权根目录可以覆盖多个子目录，默认下载位置始终单独记录。
  final List<_DownloadLocation> _grants = [];
  final Set<String> _unavailable = {};
  String _preferredPath = '';

  Future<void> _saveFolders(List<_DownloadLocation> grants, String preferred) async {
    final store = await LocalStore.instance;
    if (!await store.setDownloadLocations({'preferred': preferred, 'grants': grants.map((g) => g.toJson()).toList()})) {
      throw StateError('无法保存下载目录授权');
    }
  }

  bool get supportsFolderSelection => !kIsWeb && isDesktop;

  Future<bool> selectDownloadFolder() async => await _pickFolder(makeDefault: true) != null;

  /// 为单次下载保留目录授权，但不更改设置页的默认位置。
  Future<String?> pickTaskFolder() => _pickFolder(makeDefault: false);

  Future<String?> _pickFolder({required bool makeDefault}) async {
    final folder = await _chooseFolder();
    if (folder == null) return null;
    final path = folder.path;
    if (!await _ensureWritable(path, create: false)) throw StateError('所选目录不可写');
    final updated = [..._grants];
    // 只合并已授权的真实父目录，不从多个子目录推导授权。
    if (!updated.any((g) => !_unavailable.contains(g.path) && p.isWithin(g.path, path))) {
      updated.removeWhere((g) => p.equals(g.path, path) || p.isWithin(path, g.path));
      updated.add(folder);
    }
    final preferred = makeDefault ? path : _preferredPath;
    await _saveFolders(updated, preferred);
    _unavailable.remove(path);
    _grants
      ..clear()
      ..addAll(updated);
    if (makeDefault) {
      _preferredPath = _downloadPath = path;
      notifyListeners();
    }
    return path;
  }

  Future<_DownloadLocation?> _chooseFolder() async {
    if (!supportsFolderSelection) return null;
    final Map<String, String>? chosen;
    if (Platform.isMacOS || Platform.isWindows) {
      chosen = await _directoryChannel.invokeMapMethod<String, String>('selectFolder');
    } else {
      final String? path = await getDirectoryPath();
      // Portal 路径只保存相对于 doc 的部分，启动时使用当前运行时目录还原。
      final String? runtime = Platform.environment['XDG_RUNTIME_DIR'];
      final String? portal = runtime == null ? null : p.join(runtime, 'doc');
      final String? locator = path == null
          ? null
          : portal != null && p.isWithin(portal, path)
          ? 'portal:${p.relative(path, from: portal)}'
          : path;
      chosen = path == null ? null : {'path': path, 'bookmark': locator!};
    }
    if (chosen == null) return null;
    final String path = p.normalize(chosen['path']!);
    if (!p.isAbsolute(path)) throw StateError('目录路径无效');
    final credential = chosen['bookmark']!;
    final source = Platform.isMacOS
        ? _DirectorySource.macosBookmark
        : Platform.isWindows
        ? _DirectorySource.windowsToken
        : credential.startsWith('portal:')
        ? _DirectorySource.linuxPortal
        : _DirectorySource.directPath;
    return _DownloadLocation(source, path, credential);
  }

  String? _restoreLinuxDirectory(String locator) {
    if (!locator.startsWith('portal:')) return locator;
    final String? runtime = Platform.environment['XDG_RUNTIME_DIR'];
    if (runtime == null || runtime.isEmpty) return null;
    final String root = p.join(runtime, 'doc');
    final String path = p.normalize(p.join(root, locator.substring('portal:'.length)));
    return p.isWithin(root, path) ? path : null;
  }

  Future<void> _restoreDownloadFolders() async {
    final data = _prefs?.getDownloadLocations() ?? {};
    final old = data['locations'] as Map<String, dynamic>? ?? {};
    final selected = old[data['selected']] as Map<String, dynamic>?;
    _preferredPath = data['preferred'] as String? ?? selected?['path'] as String? ?? '';
    final locations =
        data['grants'] as List<dynamic>? ??
        old.entries.where((e) => e.key.startsWith('custom:')).map((e) => e.value).toList();
    for (final item in locations) {
      final location = _DownloadLocation.fromJson(item as Map<String, dynamic>);
      _grants.add(location);
      _unavailable.add(location.path);
      final restored = await _restoreFolder(location);
      if (restored == null || !await _ensureWritable(restored.path, create: false)) {
        LogManager.instance.e('下载目录授权不可用 ${location.path}');
        continue;
      }
      final resolved = restored.path;
      _unavailable.remove(location.path);
      _grants.last = restored;
      if (p.equals(location.path, _preferredPath) || p.isWithin(location.path, _preferredPath)) {
        final preferred = p.equals(location.path, _preferredPath)
            ? resolved
            : p.join(resolved, p.relative(_preferredPath, from: location.path));
        if (await _ensureWritable(preferred, create: false)) {
          _preferredPath = _downloadPath = preferred;
        }
      }
    }
    if (locations.isNotEmpty) await _saveFolders(_grants, _preferredPath);
  }

  Future<_DownloadLocation?> _restoreFolder(_DownloadLocation location) async {
    try {
      String? path;
      String? credential = location.credential;
      switch (location.source) {
        case _DirectorySource.macosBookmark:
          final result = await _directoryChannel.invokeMapMethod<String, String>('restoreFolder', credential);
          path = result?['path'];
          credential = result?['bookmark'] ?? credential;
        case _DirectorySource.windowsToken:
          path = await _directoryChannel.invokeMethod<String>('restoreFolder', credential);
        case _DirectorySource.linuxPortal:
          path = _restoreLinuxDirectory(credential!);
        case _DirectorySource.directPath:
          path = location.path;
      }
      if (path != null && p.isAbsolute(path)) return _DownloadLocation(location.source, p.normalize(path), credential);
    } catch (error) {
      LogManager.instance.e('无法恢复目录授权 ${location.path}: $error');
    }
    return null;
  }

  // 浏览历史与下载授权分开，避免浏览父目录时改变下载位置或移除任务授权。
  final _browserRoots = <_DownloadLocation>[];
  String? _browserPath;
  String? get browserPath => _browserPath;
  List<String> get browserPaths => [for (final root in _browserRoots) root.path];

  Future<bool> _readable(String path) async {
    try {
      await Directory(path).list(followLinks: false).isEmpty;
      return true;
    } on FileSystemException {
      return false;
    }
  }

  String _mergeRoot(_DownloadLocation folder) {
    final path = folder.path;
    for (final root in _browserRoots) {
      if (p.isWithin(root.path, path)) return root.path;
    }
    final index = _browserRoots.indexWhere((root) => p.equals(root.path, path));
    if (index >= 0) {
      if (folder.credential != null) _browserRoots[index] = folder;
      return _browserRoots[index].path;
    }
    _browserRoots.removeWhere((root) => p.isWithin(path, root.path));
    _browserRoots.add(folder);
    return path;
  }

  Future<void> _saveBrowserRoots() async {
    if (await _prefs?.setBrowserFolders({
          'selected': _browserPath,
          'roots': [
            for (final root in _browserRoots)
              if (root != _defaultRoot) root.toJson(),
          ],
        }) ==
        false) {
      throw StateError('保存浏览目录失败');
    }
  }

  _DownloadLocation? _defaultRoot;
  Future<void> _restoreBrowserRoots() async {
    final data = _prefs!.getBrowserFolders();
    final selected = data['selected'] as String?;
    _browserRoots.clear();
    _browserPath = null;
    final initial = effectiveDownloadPath;
    if (initial.isNotEmpty && await _readable(initial)) {
      _defaultRoot = _DownloadLocation(_DirectorySource.directPath, p.normalize(initial));
      _mergeRoot(_defaultRoot!);
    }
    String? active = selected;
    for (final item in data['roots'] as List? ?? const []) {
      final old = _DownloadLocation.fromJson(item as Map<String, dynamic>);
      final restored = await _restoreFolder(old);
      if (restored == null || !await _readable(restored.path)) continue;
      if (selected == old.path) active = restored.path;
      _mergeRoot(restored);
    }
    _browserPath =
        browserPaths
            .where((path) => active != null && (p.equals(path, active) || p.isWithin(path, active)))
            .firstOrNull ??
        browserPaths.firstOrNull;
    if (data.isNotEmpty) await _saveBrowserRoots();
  }

  Future<void> _pruneBrowserRoots() async {
    for (final root in _browserRoots.toList()) {
      if (!await _readable(root.path)) _browserRoots.remove(root);
    }
  }

  Future<void> refreshBrowserRoots({String? select}) async {
    if (kIsWeb) return;
    final count = _browserRoots.length;
    await _pruneBrowserRoots();
    final paths = browserPaths;
    final next = paths.contains(select)
        ? select
        : paths.contains(_browserPath)
        ? _browserPath
        : paths.firstOrNull;
    if (next == _browserPath && count == paths.length) return;
    _browserPath = next;
    await _saveBrowserRoots();
  }

  Future<bool> pickBrowserRoot() async {
    final folder = await _chooseFolder();
    if (folder == null) return false;
    if (!await _readable(folder.path)) throw StateError('所选目录无法读取');
    await _pruneBrowserRoots();
    _browserPath = _mergeRoot(folder);
    await _saveBrowserRoots();
    return true;
  }

  /// 系统默认下载路径缓存，避免每次打开设置都重新解析
  String? _resolvedDownloadPath;
  String? get resolvedDownloadPath => _resolvedDownloadPath;

  /// 终端唯一标识（UUID v4 去连字符，32 字符 hex；首次启动生成后持久化）
  String _clientId = '';
  String get clientId => _clientId;

  /// 桌面端的自动昵称在本次启动期间保持不变。
  String? _startupNickname;
  String _nickname = '';
  String get nickname => _nickname;
  set nickname(String value) {
    if (_nickname == value) return;
    _nickname = value;
    _prefs?.setNickname(value);
    notifyListeners();
  }

  /// 主题模式
  AppThemeMode _themeMode = AppThemeMode.dark;
  AppThemeMode get themeMode => _themeMode;
  set themeMode(AppThemeMode value) {
    if (_themeMode == value) return;
    _themeMode = value;
    _prefs?.setThemeMode(value.name);
    notifyListeners();
  }

  /// 任务完成时是否弹出应用内提示
  bool _notifyOnComplete = true;
  bool get notifyOnComplete => _notifyOnComplete;
  set notifyOnComplete(bool value) {
    if (_notifyOnComplete == value) return;
    _notifyOnComplete = value;
    _prefs?.setNotifyOnComplete(value);
    notifyListeners();
  }

  /// 任务列表排序维度
  TaskSortMode _sortMode = TaskSortMode.addedTime;
  TaskSortMode get sortMode => _sortMode;
  set sortMode(TaskSortMode value) {
    if (_sortMode == value) return;
    _sortMode = value;
    _prefs?.setSortMode(value.name);
    notifyListeners();
  }

  /// 排序方向：true = 升序，false = 降序（默认降序，最新在前）
  bool _sortAscending = false;
  bool get sortAscending => _sortAscending;
  set sortAscending(bool value) {
    if (_sortAscending == value) return;
    _sortAscending = value;
    _prefs?.setSortAscending(value);
    notifyListeners();
  }

  // ========== 初始化 ==========

  /// 从 shared_preferences 加载所有配置
  Future<void> initialize() async {
    _prefs = await LocalStore.instance;

    final savedTheme = AppThemeMode.fromString(_prefs?.getThemeMode() ?? 'dark');
    if (_themeMode != savedTheme) {
      _themeMode = savedTheme;
      notifyListeners();
    }

    // 偏好写入失败后插件的内存缓存可能已变更。启动重试不能据此解除限制。
    if (!_networkDisabled.failed) _networkDisabled.value = _prefs!.networkDisabled;
    if (!_mobileNetworkEnabled.failed) _mobileNetworkEnabled.value = _prefs!.getMobileNetwork();
    if (supportsFolderSelection) await _restoreDownloadFolders();
    _notifyOnComplete = _prefs?.getNotifyOnComplete() ?? true;
    _sortMode = TaskSortMode.fromString(_prefs?.getSortMode() ?? TaskSortMode.addedTime.name);
    _sortAscending = _prefs?.getSortAscending() ?? false;

    final savedName = _prefs?.getNickname() ?? '';
    _nickname = savedName;
    if (savedName.isEmpty || (isDesktop && isGeneratedNickname(savedName))) {
      // 初始化重试时复用同一昵称，下一次冷启动再更换生肖。
      _nickname = _startupNickname ??= generateAnimalNickname(
        excluding: savedName.isEmpty ? null : Zodiac.forName(savedName),
      );
      if (savedName != _nickname) await _prefs?.setNickname(_nickname);
    }

    // 终端唯一标识：首次启动生成 UUID v4（去连字符，32 字符 hex）并持久化
    _clientId = _prefs?.getClientId() ?? '';
    if (_clientId.isEmpty) {
      _clientId = const Uuid().v4().replaceAll('-', '');
      _prefs?.setClientId(_clientId);
    }

    if (_downloadPath.isEmpty) await resolveDownloadPath();
    if (supportsFolderSelection) await _restoreBrowserRoots();
    LogManager.instance.i('下载保存路径: ${_downloadPath.isNotEmpty ? _downloadPath : _resolvedDownloadPath ?? "未解析"}');
  }

  // ========== 计算属性 ==========

  /// UI 展示用：用户配置路径优先，无配置时返回系统默认路径。
  String get effectiveDownloadPath {
    if (_downloadPath.isNotEmpty) return _downloadPath;
    return _resolvedDownloadPath ?? '';
  }

  /// 尝试确保目录可写，失败返回 false。
  Future<bool> _ensureWritable(String path, {bool create = true}) async {
    try {
      final dir = Directory(path);
      if (!await dir.exists()) {
        if (!create) return false;
        await dir.create(recursive: true);
      }
      // 尝试写入临时文件验证可写性
      final Directory probe = await dir.createTemp('.write-test-');
      try {
        await File(p.join(probe.path, 'probe')).writeAsString('');
      } finally {
        await probe.delete(recursive: true);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Directory> resolveApplicationSupport() async {
    if (kIsWeb) throw UnsupportedError('浏览器没有本地应用数据目录');
    try {
      final Directory support = await getApplicationSupportDirectory();
      if (!Platform.isWindows || await _ensureWritable(support.path)) return support;
    } catch (_) {
      if (!Platform.isWindows) rethrow;
    }
    final String? path = await _directoryChannel.invokeMethod<String>('localFolder');
    if (path == null || path.isEmpty || !await _ensureWritable(path)) {
      throw StateError('无法获取可写的应用数据目录');
    }
    return Directory(path);
  }

  /// 桌面端优先使用系统下载目录；不可访问时沿用 Documents/download。
  Future<String> resolveDownloadPath() async {
    if (_resolvedDownloadPath case final String path) return path;
    // Web 传递服务端路径，存在性和写入权限由下载引擎检查。
    if (kIsWeb) {
      return _resolvedDownloadPath = const String.fromEnvironment('DOWNLOAD_PATH', defaultValue: '/downloads');
    }
    if (isDesktop) {
      try {
        final downloads = await getDownloadsDirectory();
        if (downloads != null && p.isAbsolute(downloads.path) && await _ensureWritable(downloads.path, create: false)) {
          return _resolvedDownloadPath = p.normalize(downloads.path);
        }
      } catch (error) {
        LogManager.instance.i('无法获取系统下载目录，使用应用默认目录: $error');
      }
    }
    final path = p.join((await getApplicationDocumentsDirectory()).path, 'download');
    if (!await _ensureWritable(path)) throw StateError('默认下载目录不可写');
    return _resolvedDownloadPath = path;
  }

  Future<(bool, String?)> checkAndResolveDownloadPath(BuildContext context) async {
    final path = effectiveDownloadPath;
    if (path.isEmpty) return (false, null);
    if (kIsWeb || await _ensureWritable(path, create: _downloadPath.isEmpty)) return (true, path);
    return (false, null);
  }

  /// Web 使用桌面布局。
  bool get isDesktop => kIsWeb || Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  /// 是否为移动平台
  bool get isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// 是否为 iOS 平台
  bool get isIOS => !kIsWeb && Platform.isIOS;
}
