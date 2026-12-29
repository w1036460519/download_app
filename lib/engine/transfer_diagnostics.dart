// 只处理本机内核给出的阶段、数字及枚举。诊断中不需要地址、路径或链接。
const _stages = {
  'state': '任务状态',
  'http_wait': '等待连接或传输资源',
  'http_retry': '等待自动重试',
  'manual_retry': '用户手动重试',
  'dns_failed': '域名解析失败',
  'address_rejected': '没有获准连接的地址',
  'response': '收到响应头',
  'full': '接收完整响应',
  'fallback': '回退到完整下载',
  'ranges': '分片下载计划',
  'range_failed': '分片请求失败',
  'bt_error': '节点或发现服务异常',
  'tracker': 'Tracker 通告结果',
  'dht': 'DHT 查询结果',
  'peer_connected': '节点握手完成',
  'peer_step': '节点下载阶段',
  'peer_closed': '节点会话结束',
  'peer_verified': '节点首次交付有效分片',
  'metadata': '磁链元数据已校验',
  'metadata_cache_failed': '元数据缓存写入失败',
  'layout': '文件选择已绑定',
  'piece_timeout': '分片传输停滞',
  'login': '服务器登录成功',
  'server_wait': '等待连接服务器',
  'server_failure': '服务器连接异常',
  'query': '已发送查源请求',
  'query_timeout': '查源超时',
  'query_rejected': '服务器拒绝查源',
  'sources': '收到查源回复',
  'discovery': '来源登记失败',
  'candidates': '获取候选节点失败',
  'kad': 'Kad 查源异常',
  'peer': '节点会话异常',
  'queue': '等待下载许可',
  'accepted': '已获得下载许可',
  'interrupted': '分片传输中断',
  'resume': '接力下载分片',
  'verify_failed': '分片校验失败',
  'task_failed': '任务退出',
};
final _field = RegExp(
  r'^(?:retries|server_ms|status|offset|end|redirects|ranged|total|resumable|pieces|resumed_bytes|approved|tracker|swarm|event|peers|responses|announced|incoming|mode|utp|metadata|files|bytes|mse|source|inflight|server|generation|low_id|reason|retry_ms|failures|credit|reask_s|timeout_s|retry_s|received|candidates|elapsed_ms|state|kad|direct|rank|callback|piece|inherited_bytes|retry_inherited|conn|depth|interested|choked|download|response_ms|kind|added|dropped|idle_ms|extension)=(?:[0-9]{1,20}|[A-Za-z()0-9_]{1,64})$',
);

void logTransferEvents(Map<String, dynamic> response, void Function(String)? info, void Function(String)? warning) {
  for (final protocol in const ['HTTP', 'BT', 'ED2K']) {
    final events = response['${protocol.toLowerCase()}_events'];
    _logEvents(protocol, events, info, warning);
  }
}

void _logEvents(String protocol, Object? events, void Function(String)? info, void Function(String)? warning) {
  if (events is! List) return;
  for (final event in events.take(128)) {
    if (event is! Map<String, dynamic>) continue;
    final op = event['op'];
    final stage = _stages[op];
    final detail = event['detail'];
    if (stage == null || detail is! String || detail.length > 256) continue;
    final fields = [
      '[$protocol] $stage op=$op',
      if (event['ms'] case int ms) 'ms=$ms',
      if (event['task'] case int id) 'task=$id',
      ...detail.split(' ').where(_field.hasMatch),
      if (event['count'] case int n when n > 1) 'count=$n',
    ];
    try {
      (event['warn'] == true ? warning : info)?.call(fields.join(' '));
    } catch (_) {
      // 日志写入失败不能影响管理请求的结果。
    }
  }
}
