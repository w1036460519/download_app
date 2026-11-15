/// 统一任务状态枚举
///
/// 与 download_wrapper 的 `dw_task_status_t` 完全对齐，
/// 确保下载任务的状态可以直接透传，无需映射。
///
/// | 值 | 枚举        | 来源                          | 说明           |
/// |----|------------|-------------------------------|---------------|
/// | 0  | downloading | dw: DW_TASK_STATUS_DOWNLOADING | 下载中（元数据就绪且已确认选择） |
/// | 1  | paused      | dw: DW_TASK_STATUS_PAUSED      | 暂停（含 BT 待选择文件回落） |
/// | 2  | completed   | dw: DW_TASK_STATUS_COMPLETED   | 已完成（终态） |
/// | 3  | error       | dw: DW_TASK_STATUS_ERROR       | 错误（终态）   |
/// | 4  | queued      | dw: DW_TASK_STATUS_QUEUED      | 队列等待中     |
/// | 5  | resolving   | dw: DW_TASK_STATUS_RESOLVING   | 解析中（BT 等待元数据/定名，占下载名额） |
/// | 6  | parsed      | dw: DW_TASK_STATUS_PARSED      | 解析完成（文件列表已落库，等待调度准入） |
/// | 7  | invalidated | dw: DW_TASK_STATUS_INVALIDATED | 已失效（物理文件不存在，仅可删除） |
/// | 8  | deleting    | dw: DW_TASK_STATUS_DELETING    | 删除中（等待引擎回收） |
/// | 9  | fail        | dw: DW_TASK_STATUS_FAIL        | 可重试失败（调度器自动重试） |
enum TaskStatus {
  /// 下载中
  downloading(0, '下载中'),

  /// 暂停
  paused(1, '暂停'),

  /// 已完成（终态）
  completed(2, '已完成'),

  /// 错误（终态）
  error(3, '失败'),

  /// 队列等待中（用于调度队列）
  queued(4, '队列等待中'),

  /// 解析中（BT 等待元数据/唯一名定名；就绪后按确认位转下载或回落暂停待选择）
  resolving(5, '解析中'),

  /// 解析完成（元数据就绪且文件列表已落库，等待调度准入）
  parsed(6, '解析完成'),

  /// 已失效（物理文件不存在，仅可删除）
  invalidated(7, '已失效'),

  /// 删除中（已调引擎删除，等待回收事件）
  deleting(8, '删除中'),

  /// 可重试失败（调度器自动重试）
  fail(9, '失败');

  final int value;
  final String description;
  const TaskStatus(this.value, this.description);

  /// 从整数值构造（用于数据库读取 / FFI 回调）
  static TaskStatus fromValue(int value) {
    for (final status in TaskStatus.values) {
      if (status.value == value) return status;
    }
    return TaskStatus.error;
  }
}

// ============================================================
//  download_wrapper C ABI 枚举（与 download_wrapper.h 一一对应）
// ============================================================

/// 同步返回码 / 终态原因（与 dw_reason_t 对应）
///
/// 下载操作接口的同步返回码。
///
/// | 值 | 枚举   | C 宏                  | 说明                            |
/// |----|-------|-----------------------|--------------------------------|
/// | 0  | none  | DW_REASON_NONE        | 成功 / 无错误                    |
/// | 1  | internal | DW_REASON_INTERNAL | (已弃用) 系统内部错误             |
/// | 2  | network  | DW_REASON_NETWORK  | 网络问题：超时、连接失败          |
/// | 3  | invalidInput | DW_REASON_INVALID_INPUT | (已弃用) 输入参数错误      |
/// | 4  | auth     | DW_REASON_AUTH     | 认证问题：HTTP 401/403           |
/// | 5  | error    | DW_REASON_ERROR    | 通用不可重试错误（统一错误码）     |
/// | 6  | fail     | DW_REASON_FAIL     | 可重试失败                       |
enum DwReason {
  /// 成功 / 无错误
  none(0, '操作成功'),

  /// (已弃用) 系统 / 代码 bug：写盘失败、ftruncate 失败、库内异常
  internal(1, '系统内部错误'),

  /// 网络问题：超时 / 连接失败 / 断流 / HTTP 5xx
  network(2, '网络错误'),

  /// (已弃用) 输入问题：URL 非法 / 目标文件已存在 / ResumeData 失效 / HTTP 4xx
  invalidInput(3, '输入参数错误'),

  /// 认证问题：HTTP 401/403、FTP 鉴权失败等
  auth(4, '认证失败'),

  /// 通用不可重试错误：替代 internal + invalidInput
  error(5, '操作失败'),

  /// 可重试失败
  fail(6, '操作失败，可重试');

  final int value;
  final String description;
  const DwReason(this.value, this.description);

  /// 从整数值构造（用于 FFI 回调）
  static DwReason fromValue(int value) {
    for (final reason in DwReason.values) {
      if (reason.value == value) return reason;
    }
    return DwReason.error;
  }
}

/// 日志级别（与 dw_log_level_t 对应）
///
/// | 值 | 枚举    | C 宏           | 说明     |
/// |----|--------|----------------|----------|
/// | 0  | debug  | DW_LOG_DEBUG   | 调试日志 |
/// | 1  | info   | DW_LOG_INFO    | 信息日志 |
/// | 2  | error  | DW_LOG_ERROR   | 错误日志 |
enum DwLogLevel {
  /// 调试日志
  debug(0, '调试级别日志'),

  /// 信息日志
  info(1, '信息级别日志'),

  /// 错误日志
  error(2, '错误级别日志');

  final int value;
  final String description;
  const DwLogLevel(this.value, this.description);

  static DwLogLevel fromValue(int v) {
    for (final e in DwLogLevel.values) {
      if (e.value == v) return e;
    }
    return DwLogLevel.info;
  }
}

// ============================================================
//  任务类型
// ============================================================

/// 任务类型枚举
/// 1 = Torrent 文件, 2 = HTTP, 3 = Magnet 磁力链接
class DownloadTaskType {
  static const int torrent = 1;
  static const int http = 2;
  static const int magnet = 3;

  /// 根据链接前缀判断任务类型
  ///
  /// 优先级：magnet > .torrent > http/https
  ///   - `magnet:?xt=...`            → [magnet]
  ///   - `/path/to/file.torrent`     → [torrent]
  ///   - `https://example.com/x.torrent` → [torrent]
  ///   - `http(s)://...`              → [http]
  ///   - 其他/空                    → [http]（fallback）
  static int fromLink(String link) {
    final lower = link.toLowerCase().trim();
    if (lower.startsWith('magnet:')) return magnet;
    if (lower.endsWith('.torrent') || lower.contains('.torrent?')) {
      return torrent;
    }
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      return http;
    }
    return http;
  }

  /// 是否为 Torrent 系任务（torrent 文件 或 magnet 链接）
  static bool isTorrentBased(int type) => type == torrent || type == magnet;
}
