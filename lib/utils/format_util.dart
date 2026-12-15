/// 数值格式化工具
///
/// 字节数 / 速率 / 时长的展示文本统一由本文件产出，避免各页面各写一份。
/// 约定：负值代表「未知」，统一渲染为 [unknownText]。
class FormatUtil {
  FormatUtil._();

  /// 未知值占位符
  static const String unknownText = '--';

  /// 按字节截断，避免未下完的文件四舍五入为 100%。
  static String fileProgress(int done, int size) {
    if (size <= 0 || done < 0) return unknownText;
    final tenths = done >= size
        ? 1000
        : done <= 0x7fffffffffffffff ~/ 1000
        ? done * 1000 ~/ size
        : (BigInt.from(done) * BigInt.from(1000) ~/ BigInt.from(size)).toInt();
    return '${tenths ~/ 10}.${tenths % 10}%';
  }

  /// 兼容旧任务的百分数，用同一比例绘制进度条和格式化文本。
  static double? taskFraction(double progress) {
    if (!progress.isFinite || progress < 0) return null;
    return progress <= 1 ? progress : (progress / 100).clamp(0.0, 1.0);
  }

  /// 将进度比例换算成百分比，舍去一位小数之后的数字。
  static String taskProgress(double progress, {String unknown = unknownText}) {
    if (!progress.isFinite || progress < 0) return unknown;
    final tenths = (progress * 1000).truncate();
    return '${tenths ~/ 10}.${tenths % 10}%';
  }

  static const int _kb = 1024;
  static const int _mb = 1024 * 1024;
  static const int _gb = 1024 * 1024 * 1024;
  static const int _tb = 1024 * 1024 * 1024 * 1024;

  /// 字节数 → 人类可读大小（如 `1.5 GB`）
  static String size(int bytes) {
    if (bytes < 0) return unknownText;
    if (bytes < _kb) return '$bytes B';
    if (bytes < _mb) return '${(bytes / _kb).toStringAsFixed(1)} KB';
    if (bytes < _gb) return '${(bytes / _mb).toStringAsFixed(1)} MB';
    if (bytes < _tb) return '${(bytes / _gb).toStringAsFixed(1)} GB';
    return '${(bytes / _tb).toStringAsFixed(2)} TB';
  }

  /// 速率（字节/秒）→ 人类可读速度（如 `2.3 MB/s`）
  static String speed(int bytesPerSec) {
    if (bytesPerSec < 0) return unknownText;
    if (bytesPerSec < _kb) return '$bytesPerSec B/s';
    if (bytesPerSec < _mb) {
      return '${(bytesPerSec / _kb).toStringAsFixed(1)} KB/s';
    }
    if (bytesPerSec < _gb) {
      return '${(bytesPerSec / _mb).toStringAsFixed(1)} MB/s';
    }
    return '${(bytesPerSec / _gb).toStringAsFixed(2)} GB/s';
  }

  /// 秒数 → 粗粒度时长（如 `约3分钟`），用于剩余时间展示
  ///
  /// 超过 30 天视为不可预估，返回 [unknownText]。
  static String duration(int seconds) {
    if (seconds < 0) return unknownText;
    if (seconds < 60) return '$seconds秒';
    if (seconds < 60 * 60) return '约${seconds ~/ 60}分钟';
    if (seconds < 60 * 60 * 24) return '约${seconds ~/ (60 * 60)}小时';
    final days = seconds ~/ (60 * 60 * 24);
    return days > 30 ? unknownText : '约$days天';
  }

  /// 由剩余字节与速率现算剩余时间；速率为 0 或数据未知时返回 [unknownText]
  static String eta({required int remainingBytes, required int bytesPerSec}) {
    if (remainingBytes <= 0 || bytesPerSec <= 0) return unknownText;
    return duration(remainingBytes ~/ bytesPerSec);
  }

  /// 限速值（KB/s）→ 展示文本；0 表示不限速
  static String rateLimit(int kbps) {
    if (kbps <= 0) return '不限速';
    if (kbps < 1024) return '$kbps KB/s';
    return '${(kbps / 1024).toStringAsFixed(1)} MB/s';
  }
}
