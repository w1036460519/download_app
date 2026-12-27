import 'package:flutter/foundation.dart';

import 'engine/download_engine_binding.dart';
import 'task_status.dart';
import 'utils/format_util.dart';

export 'engine/download_engine_binding.dart' show TaskKey, kKeyTypeHttp, kKeyTypeBt, kKeyTypeEd2k, kKeyTypeLocal;

/// 下载任务（内存态展示模型）
///
/// 继承 [ChangeNotifier]，可变字段变更时自动通知监听者。
/// UI 层通过 `AnimatedBuilder` 精确监听单个任务变更，无需整个列表重建。
///
/// 字段与 引擎 Task JSON 对齐，协议差异由 引擎 内部处理，
/// app 侧不再区分子类。
class DownloadTask extends ChangeNotifier {
  // ========== 标识字段（不可变） ==========

  /// 内核任务按不可复用的实例号定位。本地条目使用文件键。
  final TaskKey? key;
  String magnetLink;
  bool get canShare => key?.keyType == kKeyTypeBt || key?.keyType == kKeyTypeEd2k;

  /// 保存目录
  String savePath;

  /// 创建时间
  final DateTime createTime;

  // ========== 可变字段（私有存储 + 通知型 setter） ==========

  String _rootName = '';
  bool _isDirectory;
  String _extension;
  TaskStatus _taskStatus = TaskStatus.downloading;
  double _progress = -1.0;
  int _totalSize = -1;
  int _totalDone = -1;
  int _downloadRate = -1;
  int _uploadRate = -1;
  int modifiedAtMs;

  /// 摘要只保留诊断文本，文件、分片和速率历史由详情页按需获取。
  String lastError;
  String? statusHint;
  String? failureKind;
  int? httpStatus;

  // 只缓存打开过详情的任务的曲线，不保留文件、分片或旧状态。
  ({List<double> down, List<double> up})? _lastCurve;

  void rememberCurve(TaskSnapshot detail) {
    if (isCompleted || detail.status == TaskStatus.completed) return;
    if (detail.key != key || (detail.downloadRateHistory.isEmpty && detail.uploadRateHistory.isEmpty)) return;
    _lastCurve = (down: detail.downloadRateHistory, up: detail.uploadRateHistory);
  }

  ({List<double> down, List<double> up}) speedCurve(TaskSnapshot? detail) {
    final down = detail?.downloadRateHistory ?? const <double>[];
    final up = detail?.uploadRateHistory ?? const <double>[];
    if ((isPaused || detail?.status == TaskStatus.paused) && down.isEmpty && up.isEmpty && _lastCurve != null) {
      return _lastCurve!;
    }
    return (down: down, up: up);
  }

  /// 批量更新抑制标志：为 true 时 setter 跳过 notifyListeners
  bool _suppressNotify = false;

  // ========== 构造 ==========

  DownloadTask({
    this.key,
    this.magnetLink = '',
    this.lastError = '',
    this.failureKind,
    this.statusHint,
    this.httpStatus,
    this.modifiedAtMs = 0,
    required this.savePath,
    this._rootName = '',
    this._isDirectory = true,
    this._extension = '',
    DateTime? createTime,
    this._taskStatus = TaskStatus.downloading,
    this._progress = -1.0,
    this._totalSize = -1,
    this._totalDone = -1,
    this._downloadRate = -1,
    this._uploadRate = -1,
  }) : createTime = createTime ?? DateTime.now();

  // ========== 可变字段 getter / setter ==========

  /// 引擎 返回的任务名称，元数据尚未就绪时可能为空。
  String get rootName => _rootName;
  set rootName(String v) {
    if (_rootName == v) return;
    _rootName = v;
    if (!_suppressNotify) notifyListeners();
  }

  bool get isDirectory => _isDirectory;
  String get extension => _extension;

  void updateFileType({required bool isDirectory, required String extension}) {
    if (_isDirectory == isDirectory && _extension == extension) return;
    _isDirectory = isDirectory;
    _extension = extension;
    if (!_suppressNotify) notifyListeners();
  }

  /// 任务状态
  TaskStatus get taskStatus => _taskStatus;
  set taskStatus(TaskStatus v) {
    if (_taskStatus == v) return;
    _taskStatus = v;
    if (v == TaskStatus.completed) _lastCurve = null;
    if (!_suppressNotify) notifyListeners();
  }

  /// 总进度 (0.0 - 1.0)；-1.0 表示未知
  double get progress => _progress;
  set progress(double v) {
    if (_progress == v) return;
    _progress = v;
    if (!_suppressNotify) notifyListeners();
  }

  /// 总大小（字节）；-1 表示未知
  int get totalSize => _totalSize;
  set totalSize(int v) {
    if (_totalSize == v) return;
    _totalSize = v;
    if (!_suppressNotify) notifyListeners();
  }

  /// 已完成大小（字节）；-1 表示未知
  int get totalDone => _totalDone;
  set totalDone(int v) {
    if (_totalDone == v) return;
    _totalDone = v;
    if (!_suppressNotify) notifyListeners();
  }

  /// 下载速度（字节/秒）；-1 表示未知
  int get downloadRate => _downloadRate;
  set downloadRate(int v) {
    if (_downloadRate == v) return;
    _downloadRate = v;
    if (!_suppressNotify) notifyListeners();
  }

  /// 上传速度（字节/秒）；-1 表示未知
  int get uploadRate => _uploadRate;
  set uploadRate(int v) {
    if (_uploadRate == v) return;
    _uploadRate = v;
    if (!_suppressNotify) notifyListeners();
  }

  /// 批量更新（仅在所有字段赋值完成后触发一次 notifyListeners）
  ///
  /// 适用于合并任务摘要等一次更新多个字段的场景，
  /// 避免每个 setter 各触发一次重建。
  void applyUpdate(void Function(DownloadTask) updater) {
    _suppressNotify = true;
    try {
      updater(this);
    } finally {
      _suppressNotify = false;
      notifyListeners();
    }
  }

  // ========== 计算属性 ==========

  bool get canResume => taskStatus.canResume;

  String? statusDescription(TaskStatus status, TaskSnapshot? detail) => switch (status) {
    TaskStatus.downloading => detail != null ? detail.statusHint : statusHint,
    TaskStatus.queued || TaskStatus.resolving => detail?.statusHint ?? statusHint,
    _ => null,
  };

  /// 列表和详情共用错误提示。只展示引擎分类，不透传含路径或签名链接的诊断文本。
  String failureReason(TaskSnapshot? detail) {
    final kind = detail?.failureKind ?? failureKind;
    final code = detail?.httpStatus ?? httpStatus;
    if (kind == 'http_status' && code != null) {
      return switch (code) {
        401 => 'HTTP 401，下载需要身份验证',
        403 => 'HTTP 403，服务器拒绝访问',
        404 => 'HTTP 404，找不到资源',
        429 => 'HTTP 429，请求过于频繁',
        _ => '服务器返回 HTTP $code',
      };
    }
    return switch (kind) {
      'recovery_blocked' => TaskSnapshot.storageBlockedMessage,
      'sharing' => '文件已下载完成，分享失败，请检查来源和网络后重试',
      'kernel' => '下载失败，请检查下载来源和网络后重试',
      'dns' => '域名解析失败（DNS）',
      'tls' => '安全证书验证失败',
      'network_timeout' => '请求超时',
      'connection' => '无法连接下载服务器',
      'network' => '网络传输失败',
      'disk_full' => '磁盘空间不足',
      'permission' => '访问被拒绝，请检查保存目录权限',
      'disk_io' => '文件读写失败',
      'unexpected_eof' => '下载连接提前中断',
      'checkpoint' => '下载进度保存失败',
      'invalid_path' => '请检查下载目录和文件名',
      'invalid_response' => '下载服务器响应无效',
      'torrent' => 'BT 下载失败，请查看下载日志',
      _ => '请查看 application/logs 中的下载失败记录',
    };
  }

  /// 保留原始参数和编码。种子文件指纹不能直接作为下载链接。
  String? downloadLink([TaskSnapshot? detail]) {
    switch (key?.keyType) {
      case kKeyTypeEd2k:
        return key!.naturalKey.toLowerCase().startsWith('ed2k://') ? key!.naturalKey : null;
      case kKeyTypeHttp:
        return _httpLink;
      case kKeyTypeBt:
        for (final value in [detail?.magnetLink, magnetLink]) {
          if (value != null && _magnetScheme.hasMatch(value)) return value;
        }
        return null;
      default:
        return null;
    }
  }

  static final _magnetScheme = RegExp(r'^magnet:', caseSensitive: false);
  late final String? _httpLink = _validatedUrl(key?.naturalKey ?? '');

  static String? _validatedUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && (uri.isScheme('http') || uri.isScheme('https')) && uri.host.isNotEmpty ? value : null;
  }

  /// 是否已完成
  bool get isCompleted => taskStatus == TaskStatus.completed;

  /// 是否正在下载
  bool get isDownloading => taskStatus == TaskStatus.downloading;

  /// 是否暂停
  bool get isPaused => taskStatus == TaskStatus.paused;

  /// 是否在队列中等待
  bool get isQueued => taskStatus == TaskStatus.queued;

  String get name => rootName;

  /// 获取进度百分比字符串；未知时返回空字符串
  String get progressPercent {
    final fraction = FormatUtil.taskFraction(progress);
    return fraction == null ? '' : FormatUtil.taskProgress(fraction);
  }
}
