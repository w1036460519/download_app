class DwResult<T> {
  const DwResult({required this.code, this.message = '', this.data});

  /// 业务码。HTTP 请求成功后，仍需检查这里是否为 0。
  final int code;

  /// 供调用方展示的错误说明，可能包含用户数据，不直接写入日志。
  final String message;

  /// 解码后的业务数据，失败或接口无返回数据时为 null。
  final T? data;

  bool get isSuccess => code == 0;
}
