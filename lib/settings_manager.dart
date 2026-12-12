import 'dart:io';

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

enum _DirectorySource {
  iosDocuments,
  systemDownloads,
  androidExternalDownloads,
  privateDownloads,
  macosBookmark,
  windowsToken,
  linuxPortal,
  directPath,
}

class _DownloadLocation {
  const _DownloadLocation(this.source, this.path, [this.credential, this.originalPath]);

  factory _DownloadLocation.fromJson(Map<String, dynamic> json) => _DownloadLocation(
    _DirectorySource.values.byName(json['source'] as String),
    json['path'] as String,
    json['credential'] as String?,
    json['original_path'] as String?,
  );

  final _DirectorySource source;
  final String path;
  final String? credential;
  final String? originalPath;

  Map<String, dynamic> toJson() => {
    'source': source.name,
    'path': path,
    if (credential != null) 'credential': credential,
    if (originalPath != null) 'original_path': originalPath,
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

  /// 移动网络策略（null = 未配置）
  bool? _mobileNetworkEnabled;
  bool? get mobileNetworkEnabled => _mobileNetworkEnabled;
  set mobileNetworkEnabled(bool? value) {
    if (_mobileNetworkEnabled == value) return;
    _mobileNetworkEnabled = value;
    if (value != null) {
      _prefs?.setMobileNetwork(value);
    } else {
      _prefs?.clearMobileNetwork();
    }
    notifyListeners();
    // 偏好变更后重新评估下载闸门
    NetworkManager.instance.reevaluate();
  }

  /// 下载路径（空字符串 = 平台默认路径）
  String _downloadPath = '';

  /// 新 Wrapper 的 document 键解析后的默认下载位置。
  String? wrapperDocumentDownloadPath;
  String get downloadPath => _downloadPath;
  static const MethodChannel _directoryChannel = MethodChannel('leopard/storage');
  final Map<String, _DownloadLocation> _downloadLocations = {};
  final Map<String, String> _pathReplacements = {};
  final Set<String> _availableCustomRoots = {};

  /// 保存位置键使用首次选择的路径，授权重新解析后更新映射值。
  Map<String, String> get customDownloadPathMap => {
    for (final id in _availableCustomRoots)
      (_downloadLocations[id]!.originalPath ?? _downloadLocations[id]!.path): _downloadLocations[id]!.path,
  };

  String get downloadPathKey =>
      _downloadPath.isEmpty ? 'document' : (_downloadLocations[_selectedDownloadRoot]?.originalPath ?? _downloadPath);

  String? _selectedDownloadRoot;

  Map<String, String> get pathReplacements => Map.unmodifiable(_pathReplacements);

  Future<void> commitDownloadLocations() async {
    await _saveDownloadLocations(_downloadLocations, _selectedDownloadRoot);
    _pathReplacements.clear();
  }

  Future<void> _saveDownloadLocations(Map<String, _DownloadLocation> locations, String? selected) async {
    final store = await LocalStore.instance;
    if (!await store.setDownloadLocations({
      'selected': selected,
      'locations': locations.map((id, location) => MapEntry(id, location.toJson())),
    })) {
      throw StateError('无法保存下载目录授权');
    }
  }

  void _recordResolvedLocation(String id, _DownloadLocation location, String path, {String? credential}) {
    final previous = location.path;
    if (previous.isNotEmpty && previous != path) {
      final existing = _pathReplacements[previous];
      if (existing != null && existing != path) {
        throw StateError('下载目录的路径变更存在冲突');
      }
      _pathReplacements[previous] = path;
    }
    _downloadLocations[id] = _DownloadLocation(
      location.source,
      path,
      credential ?? location.credential,
      id.startsWith('custom:') ? (location.originalPath ?? previous) : location.originalPath,
    );
  }

  bool get supportsFolderSelection => Platform.isMacOS || Platform.isLinux || Platform.isWindows;

  Future<bool> selectDownloadFolder() async {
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
    if (chosen == null) return false;
    final String path = p.normalize(chosen['path']!);
    if (!p.isAbsolute(path) || !await _ensureWritable(path, create: false)) {
      throw StateError('所选目录不可写');
    }
    final credential = chosen['bookmark']!;
    final source = Platform.isMacOS
        ? _DirectorySource.macosBookmark
        : Platform.isWindows
        ? _DirectorySource.windowsToken
        : credential.startsWith('portal:')
        ? _DirectorySource.linuxPortal
        : _DirectorySource.directPath;
    String id = 'custom:${const Uuid().v4()}';
    for (final entry in _downloadLocations.entries) {
      final location = entry.value;
      if (location.source == source && (location.path == path || location.credential == credential)) {
        id = entry.key;
        break;
      }
    }
    final previous = _downloadLocations[id];
    final updated = {
      ..._downloadLocations,
      id: _DownloadLocation(source, path, credential, previous?.originalPath ?? previous?.path ?? path),
    };
    await _saveDownloadLocations(updated, id);
    _downloadLocations[id] = updated[id]!;
    _availableCustomRoots.add(id);
    _selectedDownloadRoot = id;
    _downloadPath = path;
    notifyListeners();
    return true;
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
    _selectedDownloadRoot = data['selected'] as String?;
    final locations = data['locations'] as Map<String, dynamic>? ?? {};
    for (final entry in locations.entries) {
      final location = _DownloadLocation.fromJson(entry.value as Map<String, dynamic>);
      _downloadLocations[entry.key] = location;
      if (!entry.key.startsWith('custom:')) continue;
      String? path;
      String? credential;
      try {
        if (location.source == _DirectorySource.macosBookmark) {
          final restored = await _directoryChannel.invokeMapMethod<String, String>(
            'restoreFolder',
            location.credential,
          );
          path = restored?['path'];
          credential = restored?['bookmark'];
        } else {
          path = await _resolveDirectorySource(location);
        }
        if (path == null || !p.isAbsolute(path) || !await _ensureWritable(path, create: false)) {
          LogManager.instance.e('下载目录授权不可用 ${entry.key}');
          continue;
        }
      } catch (error) {
        LogManager.instance.e('无法恢复下载目录授权 ${entry.key}: $error');
        continue;
      }
      final resolved = p.normalize(path);
      _recordResolvedLocation(entry.key, location, resolved, credential: credential);
      _availableCustomRoots.add(entry.key);
      if (_selectedDownloadRoot == entry.key) _downloadPath = resolved;
    }
  }

  Future<String?> _resolveDirectorySource(_DownloadLocation location) async {
    switch (location.source) {
      case _DirectorySource.iosDocuments:
        return (await getApplicationDocumentsDirectory()).path;
      case _DirectorySource.systemDownloads:
        return (await getDownloadsDirectory())?.path;
      case _DirectorySource.androidExternalDownloads:
        final external = await getExternalStorageDirectory();
        return external == null ? null : p.join(external.path, 'Downloads');
      case _DirectorySource.privateDownloads:
        return p.join((await resolveApplicationSupport()).path, 'Downloads');
      case _DirectorySource.macosBookmark:
        throw StateError('macOS 目录应通过书签恢复');
      case _DirectorySource.windowsToken:
        return _directoryChannel.invokeMethod<String>('restoreFolder', location.credential);
      case _DirectorySource.linuxPortal:
        return _restoreLinuxDirectory(location.credential!);
      case _DirectorySource.directPath:
        return location.path;
    }
  }

  /// 系统默认下载路径缓存，避免每次打开设置都重新解析
  String? _resolvedDownloadPath;
  String? get resolvedDownloadPath => _resolvedDownloadPath;

  /// 终端唯一标识（UUID v4 去连字符，32 字符 hex；首次启动生成后持久化）
  String _clientId = '';
  String get clientId => _clientId;

  /// 用户昵称（首次启动随机生成动物昵称并持久化，此后保持不变）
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

    _mobileNetworkEnabled = _prefs?.getMobileNetwork();
    await _restoreDownloadFolders();
    _notifyOnComplete = _prefs?.getNotifyOnComplete() ?? true;
    _sortMode = TaskSortMode.fromString(_prefs?.getSortMode() ?? TaskSortMode.addedTime.name);
    _sortAscending = _prefs?.getSortAscending() ?? false;

    // 昵称为空视为首次启动，随机生成动物昵称并持久化
    _nickname = _prefs?.getNickname() ?? '';
    if (_nickname.isEmpty) {
      _nickname = generateAnimalNickname();
      _prefs?.setNickname(_nickname);
    }

    // 终端唯一标识：首次启动生成 UUID v4（去连字符，32 字符 hex）并持久化
    _clientId = _prefs?.getClientId() ?? '';
    if (_clientId.isEmpty) {
      _clientId = const Uuid().v4().replaceAll('-', '');
      _prefs?.setClientId(_clientId);
    }

    await resolveDownloadPath();
    LogManager.instance.i('下载保存路径: ${_downloadPath.isNotEmpty ? _downloadPath : _resolvedDownloadPath ?? "未解析"}');
  }

  // ========== 计算属性 ==========

  /// UI 展示用：用户配置路径优先，无配置时返回系统默认路径。
  String get effectiveDownloadPath {
    if (_downloadPath.isNotEmpty) return _downloadPath;
    return wrapperDocumentDownloadPath ?? _resolvedDownloadPath ?? '';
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

  /// 按发行平台解析可写的默认目录，失败时使用应用私有下载目录。
  Future<String> resolveDownloadPath() async {
    if (_resolvedDownloadPath case final String path) return path;
    final candidates = [
      if (Platform.isIOS) _DirectorySource.iosDocuments,
      if (Platform.isMacOS || Platform.isLinux) _DirectorySource.systemDownloads,
      if (Platform.isAndroid) _DirectorySource.androidExternalDownloads,
      _DirectorySource.privateDownloads,
    ];
    for (final source in candidates) {
      final location = _downloadLocations[source.name] ?? _DownloadLocation(source, '');
      String? path;
      String? downloadPath;
      try {
        path = await _resolveDirectorySource(location);
        if (path == null || !p.isAbsolute(path)) continue;
        downloadPath = source == _DirectorySource.iosDocuments ? p.join(path, 'download') : path;
        if (!await _ensureWritable(downloadPath)) continue;
      } catch (error) {
        debugPrint('下载目录不可用 ${source.name}: $error');
        continue;
      }
      final resolved = p.normalize(path);
      // 保留 Documents 根目录用于识别 iOS 沙盒路径变化。
      _recordResolvedLocation(source.name, location, resolved);
      if (_resolvedDownloadPath == null && (!Platform.isAndroid || source != _DirectorySource.privateDownloads)) {
        _resolvedDownloadPath = p.normalize(downloadPath);
      }
    }
    if (_resolvedDownloadPath case final String path) return path;
    throw StateError(Platform.isAndroid ? '应用专属外部下载目录不可用' : '无法获取可写下载目录');
  }

  /// 检查下载路径并返回最终可用路径。
  ///
  /// 优先使用用户自定义路径；未配置或不可写时，调用 [resolveDownloadPath]
  /// 按优先级解析系统可写目录。
  Future<(bool, String?)> checkAndResolveDownloadPath(BuildContext context) async {
    // 1. 用户自定义路径
    final configured = _downloadPath.trim();
    if (configured.isNotEmpty && await _ensureWritable(configured)) {
      return (true, configured);
    }

    if (wrapperDocumentDownloadPath case final String path) {
      return await _ensureWritable(path) ? (true, path) : (false, null);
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
  Future<void> showInfoDialog(BuildContext context, {required String title, required String content}) {
    return showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('确定'))],
      ),
    );
  }

  /// 是否为桌面平台
  bool get isDesktop => Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  /// 是否为移动平台
  bool get isMobile => Platform.isAndroid || Platform.isIOS;

  /// 是否为 iOS 平台
  bool get isIOS => Platform.isIOS;
}
