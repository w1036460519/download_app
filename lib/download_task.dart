import 'package:flutter/foundation.dart';

import 'engine/download_wrapper_binding.dart';
import 'task_status.dart';
import 'utils/format_util.dart';

export 'engine/download_wrapper_binding.dart' show TaskKey, kKeyTypeHttp, kKeyTypeBt, kKeyTypeLocal;

/// 下载任务（内存态展示模型）
///
/// 继承 [ChangeNotifier]，可变字段变更时自动通知监听者。
/// UI 层通过 `AnimatedBuilder` 精确监听单个任务变更，无需整个列表重建。
///
/// 字段与 wrapper Task JSON 对齐，协议差异由 wrapper 内部处理，
/// app 侧不再区分子类。
class DownloadTask extends ChangeNotifier {
  // ========== 标识字段（不可变） ==========

  /// 任务唯一键（三元组：clientId + keyType + naturalKey）
  ///
  /// 与 wrapper 侧 union_id 对齐：
  ///   - HTTP  任务：naturalKey = url
  ///   - BT    任务：naturalKey = info_hash
  ///   - LOCAL 条目：naturalKey = root_name
  final TaskKey? key;
  final String _magnetLink;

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

  /// 引擎最近推送的详情和速率历史，文件明细按需查询。
  TaskSnapshot? latestSnapshot;

  /// 批量更新抑制标志：为 true 时 setter 跳过 notifyListeners
  bool _suppressNotify = false;

  // ========== 构造 ==========

  DownloadTask({
    this.key,
    this._magnetLink = '',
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

  /// Wrapper 返回的任务名称，元数据尚未就绪时可能为空。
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
  /// 适用于进度回调等一次更新多个字段的场景，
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

  /// 兼容旧 API：等同于 `key?.naturalKey`。
  ///
  /// UI 层（选择状态、播放器导航）以 naturalKey 作为字符串标识使用。
  /// 注意：naturalKey 在 keyType 间不冲突（url / info_hash / root_name
  /// 三类取值域互不相交），所以用 naturalKey 字符串作主键不会跨类型冲突。
  String get taskId => key?.naturalKey ?? '';

  /// 保留原始参数和编码。BT 任务的主键是哈希，不能直接作为下载链接。
  String? downloadLink([TaskSnapshot? detail]) {
    switch (key?.keyType) {
      case kKeyTypeHttp:
        return _httpLink;
      case kKeyTypeBt:
        for (final value in [detail?.magnetLink, latestSnapshot?.magnetLink, _magnetLink]) {
          if (value != null && _magnetScheme.hasMatch(value)) return value;
        }
        return null;
      default:
        return null;
    }
  }

  static final _magnetScheme = RegExp(r'^magnet:', caseSensitive: false);
  late final String? _httpLink = _validatedUrl(taskId);

  static String? _validatedUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && (uri.isScheme('http') || uri.isScheme('https')) && uri.host.isNotEmpty ? value : null;
  }

  /// 是否已完成
  bool get isCompleted => FormatUtil.taskFraction(progress) == 1;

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
