/// 下载服务通过 HTTP 返回的任务状态，对应 Rust 的 Status::code。
enum TaskStatus {
  /// 下载中
  downloading(0, '下载中'),

  /// 暂停
  paused(1, '暂停'),

  /// 已完成（终态）
  completed(2, '完成'),

  /// 本轮下载失败，可由用户手动继续
  error(3, '失败'),

  /// 队列等待中（用于调度队列）
  queued(4, '队列等待中'),

  /// HTTP 探测或 BT 元数据解析中。
  resolving(5, '解析中'),

  /// 删除中（已调引擎删除，等待回收事件）
  deleting(8, '删除中');

  final int value;
  final String description;
  const TaskStatus(this.value, this.description);

  /// 失败后沿用原任务继续，由引擎判断哪些文件区间可以复用。
  bool get canResume => this == paused || this == error;

  /// 从任务摘要或详情的 status 字段还原。
  static TaskStatus fromValue(int value) {
    for (final status in TaskStatus.values) {
      if (status.value == value) return status;
    }
    throw FormatException('未知任务状态 $value');
  }
}

/// 引擎响应的业务码。连接和鉴权错误由 HTTP 客户端统一转换。
enum DwReason {
  /// 成功 / 无错误
  none(0, '操作成功'),

  /// 服务不可用或响应格式不正确。
  internal(1, '系统内部错误'),

  /// Flutter 与下载服务之间的连接或请求失败。
  network(2, '网络错误'),

  /// 请求参数无效。
  invalidInput(3, '输入参数错误'),

  /// 下载服务拒绝访问（HTTP 401/403）。
  auth(4, '认证失败'),

  /// 任务不存在或操作失败。
  error(5, '操作失败');

  final int value;
  final String description;
  const DwReason(this.value, this.description);

  /// 从响应中的 code 字段还原。
  static DwReason fromValue(int value) {
    for (final reason in DwReason.values) {
      if (reason.value == value) return reason;
    }
    throw FormatException('未知接口返回码 $value');
  }
}
