import 'dart:io';

import 'package:flutter/foundation.dart';

import 'engine/download_wrapper_binding.dart';
import 'task_status.dart';

export 'engine/download_wrapper_binding.dart' show TaskKey, kKeyTypeHttp, kKeyTypeBt, kKeyTypeLocal;

/// 下载任务（内存态展示模型）
///
/// 继承 [ChangeNotifier]，可变字段变更时自动通知监听者。
/// UI 层通过 `AnimatedBuilder` 精确监听单个任务变更，无需整个列表重建。
///
/// 字段与 wrapper FileRecord JSON 对齐，协议差异由 wrapper 内部处理，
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

  /// 保存目录
  final String savePath;

  /// 创建时间
  final DateTime createTime;

  // ========== 可变字段（私有存储 + 通知型 setter） ==========

  String? _filename;
  String _originalRootName = '';
  String _rootName = '';
  String _fullPath = '';
  TaskStatus _taskStatus = TaskStatus.downloading;
  double _progress = -1.0;
  int _totalSize = -1;
  int _totalDone = -1;
  int _downloadRate = -1;
  int _uploadRate = -1;

  /// 批量更新抑制标志：为 true 时 setter 跳过 notifyListeners
  bool _suppressNotify = false;

  // ========== 构造 ==========

  DownloadTask({
    this.key,
    required this.savePath,
    this._filename,
    this._originalRootName = '',
    this._rootName = '',
    this._fullPath = '',
    DateTime? createTime,
    this._taskStatus = TaskStatus.downloading,
    this._progress = -1.0,
    this._totalSize = -1,
    this._totalDone = -1,
    this._downloadRate = -1,
    this._uploadRate = -1,
  }) : createTime = createTime ?? DateTime.now();

  // ========== 可变字段 getter / setter ==========

  /// 文件名
  String? get filename => _filename;
  set filename(String? v) {
    if (_filename == v) return;
    _filename = v;
    if (!_suppressNotify) notifyListeners();
  }

  /// 原始根名（PARSED 事件中的 original_root_name，即种子原始目录名）
  /// 空串 = 尚未解析（PARSED 前）。
  String get originalRootName => _originalRootName;
  set originalRootName(String v) {
    if (_originalRootName == v) return;
    _originalRootName = v;
    if (!_suppressNotify) notifyListeners();
  }

  /// save_path 下的实际根目录名（物理路径 = savePath/rootName）
  /// 空串 = 尚未定名（PARSED 前）。
  String get rootName => _rootName;
  set rootName(String v) {
    if (_rootName == v) return;
    _rootName = v;
    if (!_suppressNotify) notifyListeners();
  }

  /// 磁盘根实体全路径（来自 wrapper FileRecord.full_path，PARSED 后回填）
  /// 空串 = 尚未回填，回退到 effectiveDir 拼接值。
  String get fullPath => _fullPath.isNotEmpty ? _fullPath : effectiveDir;
  set fullPath(String v) {
    if (_fullPath == v) return;
    _fullPath = v;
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

  /// UnionID：跨客户端全局唯一标识，格式 `clientId|keyType|naturalKey`。
  ///
  /// 与 wrapper 侧 `union_id()` 输出对齐：
  ///   - `clientId` 取自 [TaskKey.clientId]（初始化时由 SettingsManager 注入）。
  ///   - `keyType` 以字符串形式出现：`HTTP` / `BT` / `LOCAL`。
  ///   - 分隔符 `|` 与 url / info_hash / root_name 取值域不相交，可无歧义 split。
  String? get unionId {
    final k = key;
    if (k == null) return null;
    final typeStr = switch (k.keyType) {
      kKeyTypeHttp => 'HTTP',
      kKeyTypeBt => 'BT',
      kKeyTypeLocal => 'LOCAL',
      _ => 'UNKNOWN',
    };
    return '${k.clientId}|$typeStr|${k.naturalKey}';
  }

  /// 是否已完成
  bool get isCompleted => progress >= 0.0 && progress >= 1.0;

  /// 是否正在下载
  bool get isDownloading => taskStatus == TaskStatus.downloading;

  /// 是否暂停
  bool get isPaused => taskStatus == TaskStatus.paused;

  /// 是否在队列中等待
  bool get isQueued => taskStatus == TaskStatus.queued;

  String get name {
    if (originalRootName.isNotEmpty) return originalRootName;
    return rootName;
  }

  /// 获取进度百分比字符串；未知时返回空字符串
  String get progressPercent {
    if (progress < 0) return '';
    final rawProgress = progress > 1.0 ? progress / 100.0 : progress;
    return '${(rawProgress * 100).toStringAsFixed(1)}%';
  }

  /// 有效落盘目录：savePath / rootName（rootName 为空时回退到 name 兼容旧数据）。
  /// 所有物理路径拼接（播放代理、文件状态判定等）统一经此获取。
  String get effectiveDir => '$savePath${Platform.pathSeparator}${rootName.isNotEmpty ? rootName : name}';
}
