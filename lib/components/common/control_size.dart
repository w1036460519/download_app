/// 控件尺寸枚举 — 对齐 Apple HIG
///
/// Apple HIG 只定义两种控件尺寸（来源：Apple HIG Accessibility）：
/// - Default（默认）：28×28 pt
/// - Minimum（最小）：20×20 pt
///
/// 用于桌面端自适应组件（[DesktopSwitch]、[DesktopDropdown] 等）的尺寸控制。
enum ControlSize {
  /// 最小尺寸（20×20 pt）
  /// 来源：Apple HIG — Minimum control size
  minimum,

  /// 默认尺寸（28×28 pt）— 默认
  /// 来源：Apple HIG — Default control size
  @Deprecated('使用 defaultSize 替代')
  regular,

  /// 默认尺寸（28×28 pt）— 默认
  /// 来源：Apple HIG — Default control size
  defaultSize,
}

/// ControlSize 尺寸数据扩展
extension ControlSizeMetrics on ControlSize {
  /// Switch 轨道尺寸（宽 × 高）
  /// 来源：Apple HIG — Default/Minimum control size
  (double width, double height) get switchTrackSize => switch (this) {
    ControlSize.minimum => (32.0, 20.0), // 最小尺寸轨道
    ControlSize.regular || ControlSize.defaultSize => (38.0, 22.0), // 默认尺寸轨道
  };

  /// Switch 滑块直径
  /// 来源：Apple HIG — Default/Minimum control size
  double get switchKnobSize => switch (this) {
    ControlSize.minimum => 16.0, // 最小尺寸滑块
    ControlSize.regular || ControlSize.defaultSize => 20.0, // 默认尺寸滑块
  };

  /// PopupButton 按钮高度
  /// 来源：Apple HIG — Default/Minimum control size
  double get popupButtonHeight => switch (this) {
    ControlSize.minimum => 20.0, // 最小控件高度
    ControlSize.regular || ControlSize.defaultSize => 28.0, // 默认控件高度
  };
}
