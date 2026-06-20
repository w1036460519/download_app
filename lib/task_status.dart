/// 统一任务状态枚举
///
/// 前 4 个值与 libcurl_wrapper 的 `tw_task_status_t` 完全对齐，
/// 确保 HTTP 下载任务的状态可以直接透传，无需映射。
/// 额外状态（queued / parsing / parsed）为 download_app 扩展，
/// 供 Torrent 任务和调度队列使用。
///
/// | 值 | 枚举        | 来源                          | 说明           |
/// |----|------------|-------------------------------|---------------|
/// | 0  | downloading | libcurl: TW_TASK_STATUS_DOWNLOADING | 下载中        |
/// | 1  | paused      | libcurl: TW_TASK_STATUS_PAUSED      | 暂停          |
/// | 2  | completed   | libcurl: TW_TASK_STATUS_COMPLETED   | 已完成（终态） |
/// | 3  | error       | libcurl: TW_TASK_STATUS_ERROR       | 错误（终态）   |
/// | 4  | queued      | download_app 扩展                    | 队列等待中     |
/// | 5  | parsing     | download_app/torrent 扩展            | 解析中        |
/// | 6  | parsed      | download_app/torrent 扩展            | 解析完成      |
enum TaskStatus {
  /// 下载中
  downloading(0, '下载中'),

  /// 暂停
  paused(1, '暂停'),

  /// 已完成（终态）
  completed(2, '已完成'),

  /// 错误（终态）
  error(3, '失败'),

  /// 队列等待中（扩展状态，用于调度队列）
  queued(4, '队列等待中'),

  /// 解析中（扩展状态，用于 Torrent 磁力链接元数据获取）
  parsing(5, '解析中'),

  /// 解析完成（扩展状态，元数据已接收，等待用户选择文件）
  parsed(6, '解析完成');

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
//  libcurl_wrapper C ABI 枚举（与 download_wrapper.h 一一对应）
// ============================================================

/// 同步返回码 / 终态原因（与 tw_reason_t 对应）
///
/// 既作为进度回调中 reason 字段（仅 status == error 时有效），
/// 也作为 add / resume / pause / delete 的同步返回码。
///
/// | 值 | 枚举          | C 宏                  | 说明                        |
/// |----|--------------|-----------------------|-----------------------------|
/// | 0  | none         | TW_REASON_NONE        | 成功 / 无错误                |
/// | 1  | internal     | TW_REASON_INTERNAL    | 系统错误：写盘失败、库内异常  |
/// | 2  | network      | TW_REASON_NETWORK     | 网络问题：超时、连接失败      |
/// | 3  | invalidInput | TW_REASON_INVALID_INPUT | 输入问题：URL非法、文件已存在 |
/// | 4  | auth         | TW_REASON_AUTH        | 认证问题：HTTP 401/403       |
enum DwReason {
  /// 成功 / 无错误
  none(0, '操作成功'),

  /// 系统 / 代码 bug：写盘失败、ftruncate 失败、库内异常
  internal(1, '系统内部错误'),

  /// 网络问题：超时 / 连接失败 / 断流 / HTTP 5xx
  network(2, '网络错误'),

  /// 输入问题：URL 非法 / 目标文件已存在 / ResumeData 失效 / HTTP 4xx
  invalidInput(3, '输入参数错误'),

  /// 认证问题：HTTP 401/403、FTP 鉴权失败等
  auth(4, '认证失败');

  final int value;
  final String description;
  const DwReason(this.value, this.description);

  /// 从整数值构造（用于 FFI 回调）
  static DwReason fromValue(int value) {
    for (final reason in DwReason.values) {
      if (reason.value == value) return reason;
    }
    return DwReason.internal;
  }
}

/// 日志级别（与 tw_log_level_t 对应）
///
/// | 值 | 枚举    | C 宏           | 说明     |
/// |----|--------|----------------|----------|
/// | 0  | debug  | TW_LOG_DEBUG   | 调试日志 |
/// | 1  | info   | TW_LOG_INFO    | 信息日志 |
/// | 2  | error  | TW_LOG_ERROR   | 错误日志 |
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
