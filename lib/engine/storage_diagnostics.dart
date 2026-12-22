import 'dart:io';

final _operation = RegExp(r'^[a-z_]{1,32}$');
final _kind = RegExp(r'^[A-Za-z]{1,40}$');
final _file = RegExp(r'^[0-9a-f]{16}$');

String _reason(String kind) => switch (kind) {
  'StorageFull' || 'DiskFull' => '磁盘空间不足',
  'QuotaExceeded' => '磁盘配额已用尽',
  'PermissionDenied' => '访问权限不足',
  'ReadOnlyFilesystem' || 'ReadOnly' => '文件系统或数据库只读',
  'FileTooLarge' => '文件超出大小限制',
  'NotFound' => '文件或目录不存在',
  'ResourceBusy' || 'DatabaseBusy' || 'DatabaseLocked' => '文件或数据库被占用',
  'InputOutputError' || 'SystemIoFailure' => '设备读写失败',
  'NotADirectory' => '路径中的目录无效',
  'CannotOpen' => '无法打开数据库',
  'WriteZero' => '写入未取得进展',
  'UnexpectedEof' => '文件提前结束',
  'Unsupported' => '存储设备不支持此操作',
  'InvalidInput' => '操作参数无效',
  _ => '存储操作失败',
};

/// 宿主在创建下载目录、读写恢复记录时也会直接操作文件。异常原文可能含绝对路径。
String hostFileError(String operation, FileSystemException error, {int? task}) {
  final code = error.osError?.errorCode;
  final kind = switch ((Platform.isWindows, code)) {
    (true, 39 || 112) || (false, 28) => 'StorageFull',
    (true, 5) || (false, 1 || 13) => 'PermissionDenied',
    (true, 2 || 3) || (false, 2) => 'NotFound',
    (true, 19) || (false, 30) => 'ReadOnlyFilesystem',
    (true, 32 || 33) || (false, 16) => 'ResourceBusy',
    (true, 223) || (false, 27) => 'FileTooLarge',
    _ => 'Other',
  };
  return [
    '[宿主存储] ${_reason(kind)} op=$operation type=${error.runtimeType}',
    if (code != null) 'osCode=$code',
    if (task != null) 'task=$task',
  ].join(' ');
}

/// 仅接收本机引擎的结构化字段。后台任务的错误也可能随成功的轮询返回。
void logStorageEvents(Object? events, void Function(String)? warning, void Function(String)? error) {
  if (events is! List) return;
  for (final event in events.take(32)) {
    if (event is! Map<String, dynamic>) continue;
    final op = event['op'];
    final kind = event['kind'];
    if (op is! String || !_operation.hasMatch(op) || kind is! String || !_kind.hasMatch(kind)) continue;
    final fallback = event['fallback'] == true;
    final message = switch ((fallback, op)) {
      (true, 'set_sparse') => '稀疏模式不可用，已回退到普通写入',
      (true, 'sync_parent') => '目录不支持同步，已跳过目录同步',
      _ => _reason(kind),
    };
    final file = event['file'];
    final fields = [
      '[引擎存储] $message op=$op kind=$kind',
      if (event['code'] case int code) '${op == 'sqlite' ? 'sqliteCode' : 'osCode'}=$code',
      if (file is String && _file.hasMatch(file)) 'file=$file',
      for (final key in ['task', 'offset', 'bytes'])
        if (event[key] case int n) '$key=$n',
    ];
    try {
      (fallback ? warning : error ?? warning)?.call(fields.join(' '));
    } catch (_) {
      // 日志目录也可能空间不足，不能改变已经执行的下载操作的结果。
    }
  }
}
