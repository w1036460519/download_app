class StrUtil {
  /// 字符串是否为空
  static bool isBlank(String? str) {
    return str == null || str.trim().isEmpty;
  }

  /// 字符串是否不为空
  static bool isNotBlank(String? str) {
    return !isBlank(str);
  }
}
