import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../log_manager.dart';
import '../settings_manager.dart';
import '../task_status.dart';
import 'http/download_wrapper_binding.dart';
import 'magnet/default_trackers.dart';

/// 引擎配置下发入口
///
/// 设置项与 C 层 `dw_config_t` 的唯一映射点：首次调用触发 `dw_init`，
/// 后续调用走 `dw_set_config` 热更新。所有下发路径统一经 [apply]，
/// 避免各处自行拼装参数导致字段漏传（如代理曾长期未下发）。
///
/// [watch] 注册后，设置页改动限速 / 并发数 / 代理会自动重新下发，
/// 无需重启应用。
class EngineConfig {
  EngineConfig._();

  /// 单连接分片数
  static const int _defaultParts = 4;

  /// 单分片最大重试次数
  static const int _maxRetries = 10;

  /// 进度回调节拍（毫秒）
  static const int _statusIntervalMs = 1000;

  /// 设置变更合并窗口：滑动条连续拖动只在停手后下发一次
  static const Duration _debounce = Duration(milliseconds: 400);

  static Timer? _pending;
  static bool _watching = false;

  /// 引擎工作目录（数据库、临时文件等）
  static String? _workDir;

  /// 初始化引擎配置
  ///
  /// 获取应用支持目录作为引擎工作目录，必须在 apply() 之前调用。
  static Future<void> initialize() async {
    final appSupportDir = await getApplicationSupportDirectory();
    _workDir = appSupportDir.path;
    // 确保目录存在
    final dir = Directory(_workDir!);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
  }

  /// 组装当前设置并下发到引擎
  ///
  /// @return 0=成功，非 0=库内返回的错误码。
  static int apply() {
    final s = SettingsManager.instance;
    // 限速在设置层以 KB/s 存储，C 层统一为 B/s。
    final downloadRateLimit = s.downloadRateLimitKbps > 0
        ? s.downloadRateLimitKbps * 1024
        : 0;
    final uploadRateLimit = s.uploadRateLimitKbps > 0
        ? s.uploadRateLimitKbps * 1024
        : 0;

    final result = DownloadWrapperBinding.setConfig(
      clientId: s.clientId,
      defaultParts: _defaultParts,
      maxRetries: _maxRetries,
      maxConcurrentDownloads: s.maxConcurrentDownloads,
      logLevel: DwLogLevel.info,
      statusCallbackIntervalMs: _statusIntervalMs,
      proxy: s.proxyUrl,
      proxyUsername: s.effectiveProxyUsername,
      proxyPassword: s.effectiveProxyPassword,
      trackers: kDefaultTrackers,
      downloadRateLimit: downloadRateLimit,
      uploadRateLimit: uploadRateLimit,
      seedRatioLimit: s.seedRatioLimit,
      workDir: _workDir,
    );
    if (result != 0) {
      LogManager.instance.e('引擎配置下发失败: code=$result');
    }
    return result;
  }

  /// 监听设置变更并防抖重新下发（幂等，重复调用只注册一次）
  static void watch() {
    if (_watching) return;
    _watching = true;
    SettingsManager.instance.addListener(_onSettingsChanged);
  }

  static void _onSettingsChanged() {
    _pending?.cancel();
    _pending = Timer(_debounce, () {
      final result = apply();
      if (result != 0) {
        LogManager.instance.e('引擎配置热更新失败: code=$result');
      } else {
        LogManager.instance.i('[OK] 引擎配置已热更新');
      }
    });
  }
}
