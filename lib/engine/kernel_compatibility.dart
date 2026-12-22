/// 与 Rust 的 API_VERSION 对齐。仅升级发布版本时无需改动。
const kernelApiVersion = 5;

/// 启动页只展示这条固定提示，避免透出系统加载器返回的本机路径。
final class KernelCompatibilityError implements Exception {
  const KernelCompatibilityError();

  String get message => '下载内核与当前应用不兼容，请更新或重新安装应用后再试。';

  @override
  String toString() => message;
}
