import 'package:flutter/cupertino.dart';

/// iOS 风格按钮组件封装
/// 
/// 提供常用的按钮样式：
/// - 填充按钮（Filled Button）
/// - 边框按钮（Outlined Button）
/// - 文字按钮（Text Button）
/// - 圆形图标按钮（Circle Icon Button）
class CupertinoButtonWidget extends StatelessWidget {
  /// 按钮文字
  final String? text;
  
  /// 按钮图标
  final IconData? icon;
  
  /// 点击回调
  final VoidCallback? onPressed;
  
  /// 按钮类型
  final CupertinoButtonType type;
  
  /// 按钮尺寸
  final CupertinoButtonSize size;
  
  /// 自定义颜色（不指定则使用默认色）
  final Color? color;
  
  /// 是否全宽显示
  final bool isFullWidth;
  
  /// 内边距
  final EdgeInsetsGeometry? padding;
  
  /// 圆角半径
  final double? borderRadius;

  const CupertinoButtonWidget({
    super.key,
    this.text,
    this.icon,
    this.onPressed,
    this.type = CupertinoButtonType.filled,
    this.size = CupertinoButtonSize.medium,
    this.color,
    this.isFullWidth = false,
    this.padding,
    this.borderRadius,
  });

  /// 填充按钮
  const CupertinoButtonWidget.filled({
    super.key,
    this.text,
    this.icon,
    this.onPressed,
    this.size = CupertinoButtonSize.medium,
    this.color,
    this.isFullWidth = false,
    this.padding,
    this.borderRadius,
  }) : type = CupertinoButtonType.filled;

  /// 边框按钮
  const CupertinoButtonWidget.outlined({
    super.key,
    this.text,
    this.icon,
    this.onPressed,
    this.size = CupertinoButtonSize.medium,
    this.color,
    this.isFullWidth = false,
    this.padding,
    this.borderRadius,
  }) : type = CupertinoButtonType.outlined;

  /// 文字按钮
  const CupertinoButtonWidget.text({
    super.key,
    this.text,
    this.icon,
    this.onPressed,
    this.size = CupertinoButtonSize.medium,
    this.color,
    this.isFullWidth = false,
    this.padding,
    this.borderRadius,
  }) : type = CupertinoButtonType.text;

  /// 圆形图标按钮
  const CupertinoButtonWidget.circle({
    super.key,
    required this.icon,
    this.onPressed,
    this.size = CupertinoButtonSize.medium,
    this.color,
    this.padding,
    this.borderRadius,
  }) : text = null,
       type = CupertinoButtonType.circle,
       isFullWidth = false;

  @override
  Widget build(BuildContext context) {
    final isDisabled = onPressed == null;
    final effectiveColor = color ?? CupertinoColors.activeBlue;
    final effectivePadding = padding ?? _getDefaultPadding();
    final effectiveBorderRadius = borderRadius ?? _getBorderRadius();

    switch (type) {
      case CupertinoButtonType.filled:
        return _buildFilledButton(context, isDisabled, effectiveColor, effectivePadding, effectiveBorderRadius);
      case CupertinoButtonType.outlined:
        return _buildOutlinedButton(context, isDisabled, effectiveColor, effectivePadding, effectiveBorderRadius);
      case CupertinoButtonType.text:
        return _buildTextButton(context, isDisabled, effectiveColor, effectivePadding);
      case CupertinoButtonType.circle:
        return _buildCircleButton(context, isDisabled, effectiveColor);
    }
  }

  /// 构建填充按钮
  Widget _buildFilledButton(
    BuildContext context,
    bool isDisabled,
    Color effectiveColor,
    EdgeInsetsGeometry effectivePadding,
    double effectiveBorderRadius,
  ) {
    final child = _buildChild(context, isDisabled, CupertinoColors.white);
    
    final button = CupertinoButton.filled(
      padding: effectivePadding,
      borderRadius: BorderRadius.circular(effectiveBorderRadius),
      onPressed: onPressed,
      child: child,
    );

    if (isFullWidth) {
      return SizedBox(width: double.infinity, child: button);
    }
    return button;
  }

  /// 构建边框按钮
  Widget _buildOutlinedButton(
    BuildContext context,
    bool isDisabled,
    Color effectiveColor,
    EdgeInsetsGeometry effectivePadding,
    double effectiveBorderRadius,
  ) {
    final child = _buildChild(context, isDisabled, effectiveColor);
    
    final button = CupertinoButton(
      padding: effectivePadding,
      borderRadius: BorderRadius.circular(effectiveBorderRadius),
      color: CupertinoColors.tertiarySystemBackground.resolveFrom(context),
      onPressed: onPressed,
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: isDisabled 
                ? CupertinoColors.systemGrey4.resolveFrom(context)
                : effectiveColor,
            width: 1,
          ),
          borderRadius: BorderRadius.circular(effectiveBorderRadius),
        ),
        child: child,
      ),
    );

    if (isFullWidth) {
      return SizedBox(width: double.infinity, child: button);
    }
    return button;
  }

  /// 构建文字按钮
  Widget _buildTextButton(
    BuildContext context,
    bool isDisabled,
    Color effectiveColor,
    EdgeInsetsGeometry effectivePadding,
  ) {
    final child = _buildChild(context, isDisabled, effectiveColor);
    
    final button = CupertinoButton(
      padding: effectivePadding,
      onPressed: onPressed,
      child: child,
    );

    if (isFullWidth) {
      return SizedBox(width: double.infinity, child: button);
    }
    return button;
  }

  /// 构建圆形图标按钮
  Widget _buildCircleButton(BuildContext context, bool isDisabled, Color effectiveColor) {
    final dimension = _getCircleDimension();
    
    return CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      child: Container(
        width: dimension,
        height: dimension,
        decoration: BoxDecoration(
          color: isDisabled
              ? CupertinoColors.systemGrey5.resolveFrom(context)
              : effectiveColor.withValues(alpha: 0.15),
          shape: BoxShape.circle,
        ),
        child: Icon(
          icon,
          color: isDisabled
              ? CupertinoColors.systemGrey.resolveFrom(context)
              : effectiveColor,
          size: dimension * 0.5,
        ),
      ),
    );
  }

  /// 构建子组件（文字+图标）
  Widget _buildChild(BuildContext context, bool isDisabled, Color textColor) {
    final effectiveTextColor = isDisabled 
        ? CupertinoColors.systemGrey.resolveFrom(context)
        : textColor;
    final fontSize = _getFontSize();

    if (text != null && icon != null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: effectiveTextColor, size: fontSize + 2),
          const SizedBox(width: 4),
          Text(
            text!,
            style: TextStyle(
              color: effectiveTextColor,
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
          color: effectiveTextColor,
          fontSize: fontSize,
          fontWeight: FontWeight.w500,
        ),
      );
    } else if (icon != null) {
      return Icon(icon, color: effectiveTextColor, size: fontSize + 4);
    }
    
    return const SizedBox.shrink();
  }

  /// 获取默认内边距
  EdgeInsetsGeometry _getDefaultPadding() {
    switch (size) {
      case CupertinoButtonSize.small:
        return const EdgeInsets.symmetric(horizontal: 12, vertical: 6);
      case CupertinoButtonSize.medium:
        return const EdgeInsets.symmetric(horizontal: 16, vertical: 10);
      case CupertinoButtonSize.large:
        return const EdgeInsets.symmetric(horizontal: 24, vertical: 14);
    }
  }

  /// 获取圆角半径
  double _getBorderRadius() {
    switch (size) {
      case CupertinoButtonSize.small:
        return 6;
      case CupertinoButtonSize.medium:
        return 8;
      case CupertinoButtonSize.large:
        return 10;
    }
  }

  /// 获取字体大小
  double _getFontSize() {
    switch (size) {
      case CupertinoButtonSize.small:
        return 13;
      case CupertinoButtonSize.medium:
        return 15;
      case CupertinoButtonSize.large:
        return 17;
    }
  }

  /// 获取圆形按钮尺寸
  double _getCircleDimension() {
    switch (size) {
      case CupertinoButtonSize.small:
        return 32;
      case CupertinoButtonSize.medium:
        return 44;
      case CupertinoButtonSize.large:
        return 56;
    }
  }
}

/// 按钮类型枚举
enum CupertinoButtonType {
  /// 填充按钮
  filled,
  
  /// 边框按钮
  outlined,
  
  /// 文字按钮
  text,
  
  /// 圆形图标按钮
  circle,
}

/// 按钮尺寸枚举
enum CupertinoButtonSize {
  /// 小尺寸
  small,
  
  /// 中尺寸（默认）
  medium,
  
  /// 大尺寸
  large,
}
