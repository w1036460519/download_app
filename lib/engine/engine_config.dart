import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../playback_history.dart';
import '../local_store.dart';
import '../log_manager.dart';
import '../settings_manager.dart';
import 'download_engine_binding.dart';

enum BtProxyType {
  none('关闭'),
  socks5('SOCKS5 代理'),
  http('HTTP 代理');

  const BtProxyType(this.label);
  final String label;
}

/// 下载器共用一份代理配置。是否启用由代理类型决定。
class ProxySettings {
  const ProxySettings(this.type, this.host, this.port, this.username, this.password);

  final BtProxyType type;
  final String host;
  final int port;
  final String username;
  final String password;

  factory ProxySettings.read(LocalStore prefs) {
    final saved = prefs.getBtProxyType();
    final type = saved == null ? BtProxyType.none : BtProxyType.values.byName(saved);
    if (type == BtProxyType.none) return const ProxySettings(BtProxyType.none, '', 0, '', '');
    final auth = prefs.getProxyAuthEnabled() ?? false;
    return ProxySettings(
      type,
      prefs.getProxyHost() ?? '',
      prefs.getProxyPort() ?? 0,
      auth ? prefs.getProxyUsername() ?? '' : '',
      auth ? prefs.getProxyPassword() ?? '' : '',
    );
  }

  String get address {
    final value = host.trim();
    if (value.startsWith('[') && value.endsWith(']') && value.contains(':')) {
      return value.substring(1, value.length - 1);
    }
    return value;
  }

  static bool _validHost(String value) {
    if (value.isEmpty) return false;
    if (value.contains(':')) {
      if (!RegExp(r'^[0-9a-fA-F:.]+$').hasMatch(value)) return false;
      try {
        Uri.parseIPv6Address(value);
        return true;
      } on FormatException {
        return false;
      }
    }
    if (RegExp(r'^[\d.]+$').hasMatch(value)) {
      final parts = value.split('.');
      return parts.length == 4 &&
          parts.every((v) => v.length <= 3 && (int.tryParse(v) ?? 256) < 256 && (v == '0' || !v.startsWith('0')));
    }
    // URL 解析器会尝试把以十进制或十六进制标签结尾的主机解释成 IPv4。
    final domain = value.endsWith('.') ? value.substring(0, value.length - 1) : value;
    final parts = domain.split('.');
    if (RegExp(r'^(?:[0-9]+|0[xX][0-9a-fA-F]*)$').hasMatch(parts.last)) return false;
    final label = RegExp(r'^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$');
    return domain.length <= 253 && parts.every(label.hasMatch);
  }

  String? get error {
    if (type == BtProxyType.none) return null;
    if (!_validHost(address)) return '请输入域名或 IP 地址，不要包含协议、端口或路径';
    if (port < 1 || port > 65535) return '请输入 1–65535 之间的端口';
    if (username.isEmpty != password.isEmpty) return '用户名和密码需要同时填写或同时留空';
    final control = RegExp(r'[\x00-\x1f\x7f-\x9f]');
    if (control.hasMatch(username) || control.hasMatch(password)) return '用户名和密码不能包含控制字符';
    if (type == BtProxyType.http && username.contains(':')) return 'HTTP 代理用户名不能包含冒号';
    if (type == BtProxyType.socks5 && (utf8.encode(username).length > 255 || utf8.encode(password).length > 255)) {
      return 'SOCKS5 用户名和密码各不能超过 255 字节';
    }
    return null;
  }

  Map<String, Object?>? get request {
    if (type == BtProxyType.none) return null;
    final message = error;
    if (message != null) throw FormatException(message);
    return {
      'type': type.name,
      'host': address,
      'port': port,
      if (username.isNotEmpty) 'username': username,
      if (password.isNotEmpty) 'password': password,
    };
  }
}

/// 与 Rust tracker::wire 对齐。最终的地址策略、去重和容量由具体任务判定。
const maxTrackers = 512;
const _reservedTrackerParams = {
  'info_hash',
  'peer_id',
  'port',
  'uploaded',
  'downloaded',
  'left',
  'compact',
  'event',
  'key',
  'trackerid',
  'numwant',
  'no_peer_id',
  'ip',
};

bool isValidTracker(String value) {
  if (value.length > 4096 || RegExp(r'[\s\x00-\x1f\x7f-\x9f]').hasMatch(value)) return false;
  try {
    final uri = Uri.parse(value);
    return const {'udp', 'http', 'https'}.contains(uri.scheme) &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasFragment &&
        (uri.scheme != 'udp' || uri.hasPort) &&
        (!uri.hasPort || (uri.port >= 1 && uri.port <= 65535)) &&
        utf8.encode(uri.toString()).length <= 4096 &&
        !uri.queryParametersAll.keys.any((key) => _reservedTrackerParams.contains(key.toLowerCase()));
  } on FormatException {
    return false;
  }
}

/// 设置写入以管理服务的回执为准。
/// 本地偏好保留完整选项，引擎实际接收的字段见 [apply]。
class EngineConfig extends ChangeNotifier {
  EngineConfig._();

  static EngineConfig? _instance;
  static EngineConfig get instance => _instance ??= EngineConfig._();

  /// HTTP 分片首次请求失败后，可以再试的次数。
  static const int _maxRetries = 10;

  LocalStore? _prefs;

  /// 引擎和日志使用同一应用文档目录下的 application/db 和 application/logs。下载文件另存到任务指定的目录。
  String? _documentsDir;

  /// HTTP、BT 和 ED2K 共用下载名额。
  static const downloadChoices = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 15, DownloadEngineBinding.defaultDownloads];
  int _maxConcurrentDownloads = DownloadEngineBinding.defaultDownloads;
  int get maxConcurrentDownloads => _maxConcurrentDownloads;

  Future<void> saveMaxConcurrentDownloads(int value) async {
    if (value == _maxConcurrentDownloads) return;
    if (!downloadChoices.contains(value) || proxyError != null) throw StateError('下载配置无效');
    if (await _apply(_proxy, downloads: value) != 0) throw StateError('同时下载数未生效');
    _maxConcurrentDownloads = value;
    notifyListeners();
    if (!await _prefs!.setMaxConcurrentDownloads(value)) throw StateError('无法保存同时下载数');
  }

  /// BT 与 ED2K 共用分享策略，0 表示不限。
  int _seedRatioLimit = 0;
  int get seedRatioLimit => _seedRatioLimit;
  bool _seedingEnabled = true;
  bool get seedingEnabled => _seedingEnabled;

  Future<void> saveSharing({required int ratio, required bool enabled}) async {
    if (ratio < 0 || ratio > 10 || proxyError != null) throw StateError('分享参数无效');
    if (await _apply(_proxy, ratio: ratio, sharing: enabled) != 0) throw StateError('分享设置未完全生效');
    _seedingEnabled = enabled;
    _seedRatioLimit = ratio;
    notifyListeners();
    final prefs = _prefs!;
    if (!await prefs.setSeedRatioLimit(ratio) || !await prefs.setSeedingEnabled(enabled)) {
      throw StateError('无法保存分享设置');
    }
  }

  final _limits = <bool, int>{};
  int? limit(bool upload) => _limits[upload];

  Future<void> saveLimit(bool upload, int bytesPerSecond) async {
    final result = await DownloadEngineBinding.setLimit(upload: upload, bytesPerSecond: bytesPerSecond);
    if (!result.isSuccess) throw StateError(result.message);
    _limits[upload] = bytesPerSecond;
    notifyListeners();
  }

  ProxySettings _proxy = const ProxySettings(BtProxyType.none, '', 0, '', '');
  String? _proxyReadError;
  String? get proxyError =>
      _proxyReadError ?? _proxy.error ?? (_proxy.type == BtProxyType.none ? null : '当前内核不支持下载代理。关闭代理后将直接连接下载来源。');
  BtProxyType get btProxyType => _proxy.type;
  String get proxyHost => _proxy.host;
  int get proxyPort => _proxy.port;
  String get proxyUsername => _proxy.username;
  String get proxyPassword => _proxy.password;

  /// 启动遇到无效的代理配置时，只能在用户明确同意后关闭。
  Future<void> disableProxy() async {
    final prefs = await LocalStore.instance;
    if (!await prefs.setBtProxyType(BtProxyType.none.name)) {
      throw StateError('无法关闭代理');
    }
    _proxyReadError = null;
    _proxy = ProxySettings(BtProxyType.none, proxyHost, proxyPort, '', '');
    notifyListeners();
  }

  DiscoveryNodes _activeNodes = DiscoveryNodes.parse({});
  DiscoveryNodes? _pendingNodes;
  DiscoveryNodes get nodes => _pendingNodes ?? _activeNodes;
  bool get nodesPending => _pendingNodes != null;
  bool _invalidNodes = false;
  bool get invalidNodes => _invalidNodes;
  ValueListenable<InboundStatus?> get inbound => DownloadEngineBinding.inbound;
  bool get inboundUnavailable {
    final status = inbound.value;
    return status != null && [status.bt, status.utp, status.ed2k].contains(InboundState.unavailable);
  }

  /// 缺少来源时允许先添加任务，提醒用户如何开始发现节点。
  String? sourceHint(Iterable<String> links) {
    if (kIsWeb) return null;
    if (!_activeNodes.hasEd2k && links.any((link) => link.toLowerCase().startsWith('ed2k://'))) {
      return nodes.hasEd2k ? '重启应用后启用已保存的 ED2K 来源' : 'ED2K 暂无来源，请在设置中配置 P2P 节点';
    }
    if (!_activeNodes.hasDht &&
        trackers.isEmpty &&
        links.any((link) {
          if (!link.toLowerCase().startsWith('magnet:')) return false;
          return !RegExp(r'(?:^|&)tr=[^&]+', caseSensitive: false).hasMatch(Uri.tryParse(link)?.query ?? '');
        })) {
      return nodes.hasDht ? '重启应用后启用已保存的 BT DHT 节点' : '磁链缺少来源，请在设置中添加 Tracker 或 BT DHT 节点';
    }
    return null;
  }

  // 节点属于 Rust 启动参数。保存不会变更当前会话，也不会重启正在运行的任务。
  Future<void> saveNodes(DiscoveryNodes value) async {
    final encoded = jsonEncode(value);
    final store = await LocalStore.instance;
    if (!await store.setDiscoveryNodes(encoded)) throw StateError('无法保存节点设置');
    _pendingNodes = encoded == jsonEncode(_activeNodes) ? null : value;
    _invalidNodes = false;
    notifyListeners();
  }

  void _loadNodes(LocalStore store) {
    _pendingNodes = null;
    _invalidNodes = false;
    try {
      final saved = store.getDiscoveryNodes();
      _activeNodes = saved == null ? DiscoveryNodes.defaults() : DiscoveryNodes.decode(saved);
      return;
    } on FormatException {
      _invalidNodes = true;
    } on TypeError {
      _invalidNodes = true;
    }
    _activeNodes = DiscoveryNodes.parse({});
    LogManager.instance.w('[引擎] 节点配置无效，本次启动已停用引导节点及直连来源');
  }

  List<String> _trackers = const [];
  List<String> get trackers => _trackers;

  Future<void> saveTrackers(List<String> trackers) async {
    final updated = List<String>.unmodifiable(trackers.map((s) => s.trim()).where((s) => s.isNotEmpty).toSet());
    if (updated.length > maxTrackers) throw const FormatException('最多可设置 $maxTrackers 个 Tracker');
    if (!updated.every(isValidTracker)) throw const FormatException('Tracker 地址无效');
    if (listEquals(_trackers, updated)) return;
    // 保存按钮等待引擎确认，避免窗口已经关闭，后台才发现配置无法应用。
    if (_documentsDir != null && await _apply(_proxy, trackers: updated) != 0) {
      throw StateError('Tracker 设置未生效');
    }
    final store = await LocalStore.instance;
    if (!await store.setTrackers(updated)) throw StateError('无法保存 Tracker 设置');
    _trackers = updated;
    notifyListeners();
  }

  /// 先恢复引擎偏好和播放记录。启动服务前还要等网络策略就绪。
  Future<void> initialize() async {
    final prefs = _prefs = await LocalStore.instance;

    // 浏览器连接已运行的引擎，工作目录由服务端确定。
    final documents = kIsWeb ? '/' : (await getApplicationDocumentsDirectory()).path;
    _documentsDir = documents;
    await PlaybackHistory.instance.initialize(documents);

    _trackers = List.unmodifiable(
      (prefs.getTrackers() ?? const <String>[]).map((s) => s.trim()).where(isValidTracker).toSet().take(maxTrackers),
    );
    final downloads = prefs.getMaxConcurrentDownloads();
    _maxConcurrentDownloads = downloads != null && downloadChoices.contains(downloads)
        ? downloads
        : DownloadEngineBinding.defaultDownloads;
    _seedRatioLimit = (prefs.getSeedRatioLimit() ?? 0).clamp(0, 10);
    _seedingEnabled = prefs.getSeedingEnabled() ?? true;
    if (kIsWeb) return;
    _loadNodes(prefs);
    _proxyReadError = null;
    try {
      _proxy = ProxySettings.read(prefs);
    } on ArgumentError {
      _proxyReadError = '保存的代理类型无法识别';
    } on TypeError {
      _proxyReadError = '保存的代理配置无法读取';
    }
  }

  /// 本机服务首次收到配置时启动，之后只更新设置。Web 沿用服务端配置。
  Future<int> apply() async {
    if (proxyError != null) {
      LogManager.instance.e('[引擎] 保存的代理配置无效，已阻止启动');
      return 3;
    }
    final code = await _apply(_proxy);
    if (code == 0 && !kIsWeb) {
      _limits.clear();
      for (final upload in [false, true]) {
        final limit = await DownloadEngineBinding.getLimit(upload: upload);
        if (limit.isSuccess) _limits[upload] = limit.data!;
      }
      notifyListeners();
    }
    return code;
  }

  Future<int> _apply(ProxySettings proxy, {List<String>? trackers, int? ratio, bool? sharing, int? downloads}) async {
    final settings = SettingsManager.instance;
    final documents = _documentsDir;
    if (documents == null) {
      LogManager.instance.e('[引擎] 配置未下发，工作目录尚未初始化');
      return -1;
    }

    return DownloadEngineBinding.setConfig(
      clientId: settings.clientId,
      nodes: _activeNodes,
      maxRetries: _maxRetries,
      maxConcurrentDownloads: downloads ?? _maxConcurrentDownloads,
      trackers: trackers ?? _trackers,
      proxy: proxy.request,
      seedRatioLimit: ratio ?? _seedRatioLimit,
      seedingEnabled: sharing ?? _seedingEnabled,
      documentPath: documents,
    );
  }
}
