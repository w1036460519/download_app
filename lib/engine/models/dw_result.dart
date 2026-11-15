class DwResult<T> {
  const DwResult({required this.code, this.message = '', this.data});

  /// 原生响应码，0 表示成功。
  final int code;
  /// 原生或 FFI 封装层返回的错误说明，缺省为空字符串。
  final String message;
  /// 解码后的业务数据，失败或接口无返回数据时为 null。
  final T? data;

  bool get isSuccess => code == 0;
}
