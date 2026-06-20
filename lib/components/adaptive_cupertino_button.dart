import 'package:flutter/cupertino.dart';
import '../utils/responsive_layout.dart';

/// 自适应 Cupertino 按钮
///
/// 根据屏幕类型自动调整按钮尺寸、内边距和交互反馈：
/// - 移动端: 符合 HIG 标准的最小 44px 点击区域
/// - 桌面端: 更紧凑的尺寸(32-36px)，支持悬停效果
///
/// 使用示例：
/// ```dart
/// AdaptiveCupertinoButton.filled(
///   text: '开始下载',
///   onPressed: () => startDownload(),
/// )
/// ```
class AdaptiveCupertinoButton extends StatelessWidget {
  /// 按钮文字
  final String? text;
  
  /// 按钮图标
  final IconData? icon;
  
  /// 点击回调
  final VoidCallback? onPressed;
  
  /// 按钮类型
  final AdaptiveButtonType type;
  
  /// 是否禁用
  final bool disabled;
  
  /// 自定义颜色
  final Color? color;
  
  const AdaptiveCupertinoButton({
    this.text,
    this.icon,
    this.onPressed,
    this.type = AdaptiveButtonType.filled,
    this.disabled = false,
    this.color,
    super.key,
  });
  
  /// 填充按钮
  const AdaptiveCupertinoButton.filled({
    this.text,
    this.icon,
    this.onPressed,
    this.disabled = false,
    this.color,
    super.key,
  }) : type = AdaptiveButtonType.filled;
  
  /// 边框按钮
  const AdaptiveCupertinoButton.outlined({
    this.text,
    this.icon,
    this.onPressed,
    this.disabled = false,
    this.color,
    super.key,
  }) : type = AdaptiveButtonType.outlined;
  
  /// 文字按钮
  const AdaptiveCupertinoButton.text({
    this.text,
    this.icon,
    this.onPressed,
    this.disabled = false,
    this.color,
    super.key,
  }) : type = AdaptiveButtonType.text;
  
  @override
  Widget build(BuildContext context) {
    final isDesktop = ResponsiveValue.isDesktop(context);
    final effectiveColor = color ?? CupertinoColors.activeBlue;
    
    // 根据屏幕类型调整尺寸
    final padding = EdgeInsets.symmetric(
      horizontal: isDesktop ? 12 : 16,
      vertical: isDesktop ? 6 : 10,
    );
    
    final minSize = isDesktop ? 32.0 : 44.0;
    
    switch (type) {
      case AdaptiveButtonType.filled:
        return _buildFilledButton(context, effectiveColor, padding, minSize);
      case AdaptiveButtonType.outlined:
        return _buildOutlinedButton(context, effectiveColor, padding, minSize);
      case AdaptiveButtonType.text:
        return _buildTextButton(context, effectiveColor, padding, minSize);
    }
  }
  
  Widget _buildFilledButton(
    BuildContext context,
    Color color,
    EdgeInsetsGeometry padding,
    double minSize,
  ) {
    final child = _buildChild(context);
    
    if (disabled) {
      return Opacity(
        opacity: 0.5,
        child: CupertinoButton.filled(
          padding: padding,
          minSize: minSize,
          onPressed: null,
          child: child,
        ),
      );
    }
    
    return CupertinoButton.filled(
      padding: padding,
      minSize: minSize,
      onPressed: onPressed,
      child: child,
    );
  }
  
  Widget _buildOutlinedButton(
    BuildContext context,
    Color color,
    EdgeInsetsGeometry padding,
    double minSize,
  ) {
    final child = _buildChild(context);
    final borderColor = disabled 
        ? CupertinoColors.systemGrey4.resolveFrom(context)
        : color;
    
    return CupertinoButton(
      padding: padding,
      minSize: minSize,
      color: CupertinoColors.tertiarySystemBackground.resolveFrom(context),
      onPressed: disabled ? null : onPressed,
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: borderColor, width: 1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );
  }
  
  Widget _buildTextButton(
    BuildContext context,
    Color color,
    EdgeInsetsGeometry padding,
    double minSize,
  ) {
    final child = _buildChild(context);
    
    return CupertinoButton(
      padding: padding,
      minSize: minSize,
      onPressed: disabled ? null : onPressed,
      child: child,
    );
  }
  
  Widget _buildChild(BuildContext context) {
    final textColor = disabled
        ? CupertinoColors.systemGrey.resolveFrom(context)
        : (type == AdaptiveButtonType.filled 
            ? CupertinoColors.white 
            : color ?? CupertinoColors.activeBlue);
    
    final fontSize = AdaptiveFontSize.medium(context);
    
    if (text != null && icon != null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: textColor, size: fontSize + 2),
          SizedBox(width: AdaptiveSpacing.xs(context)),
          Text(
            text!,
            style: TextStyle(
              color: textColor,
              fontSize: fontSize,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      );
    } else if (text != null) {
      return Text(
        text!,
        style: TextStyle(
          color: textColor,
          fontSize: fontSize,
          fontWeight: FontWeight.w500,
        ),
      );
    } else if (icon != null) {
      return Icon(icon, color: textColor, size: fontSize + 4);
    }
    
    return const SizedBox.shrink();
  }
}

/// 按钮类型枚举
enum AdaptiveButtonType {
  /// 填充按钮（实心背景）
  filled,
  
  /// 边框按钮（透明背景+边框）
  outlined,
  
  /// 文字按钮（无边框无背景）
  text,
}
