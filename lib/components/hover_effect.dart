import 'package:flutter/cupertino.dart';
import '../utils/responsive_layout.dart';

/// 悬停效果容器
///
/// 为桌面端提供鼠标悬停交互反馈，移动端自动降级为普通点击。
/// 
/// 特性：
/// - 桌面端：悬停时改变透明度/背景色，显示手型光标
/// - 移动端：仅响应点击/长按，无悬停效果
/// - 支持自定义悬停子组件（hoverChild）
///
/// 使用示例：
/// ```dart
/// HoverEffect(
///   onTap: () => openTask(),
///   onSecondaryTap: () => showContextMenu(),  // 右键菜单
///   hoverChild: Container(color: Colors.grey.withValues(alpha: 0.1)),
///   child: TaskListItem(),
/// )
/// ```
class HoverEffect extends StatefulWidget {
  /// 默认子组件
  final Widget child;
  
  /// 悬停时显示的子组件（可选）
  /// 如果未提供，则通过透明度变化实现悬停效果
  final Widget? hoverChild;
  
  /// 点击回调
  final VoidCallback? onTap;
  
  /// 右键点击回调（仅桌面端）
  final VoidCallback? onSecondaryTap;
  
  /// 长按回调（仅移动端）
  final VoidCallback? onLongPress;
  
  /// 悬停时的目标透明度（默认 0.85）
  final double hoverOpacity;
  
  /// 动画持续时间
  final Duration animationDuration;
  
  const HoverEffect({
    required this.child,
    this.hoverChild,
    this.onTap,
    this.onSecondaryTap,
    this.onLongPress,
    this.hoverOpacity = 0.85,
    this.animationDuration = const Duration(milliseconds: 150),
    super.key,
  });
  
  @override
  State<HoverEffect> createState() => _HoverEffectState();
}

class _HoverEffectState extends State<HoverEffect> {
  bool _isHovered = false;
  
  @override
  Widget build(BuildContext context) {
    final isDesktop = ResponsiveValue.isDesktop(context);
    
    // 移动端：直接使用 GestureDetector
    if (!isDesktop) {
      return GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: widget.child,
      );
    }
    
    // 桌面端：添加 MouseRegion 和右键支持
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: widget.onTap != null 
          ? SystemMouseCursors.click 
          : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: widget.onTap,
        onSecondaryTap: widget.onSecondaryTap,
        child: AnimatedOpacity(
          opacity: _isHovered ? widget.hoverOpacity : 1.0,
          duration: widget.animationDuration,
          child: _isHovered && widget.hoverChild != null
              ? widget.hoverChild!
              : widget.child,
        ),
      ),
    );
  }
}

/// 悬停高亮卡片
///
/// 专为列表项设计的悬停效果组件，悬停时显示浅色背景。
///
/// 使用示例：
/// ```dart
/// HoverHighlightCard(
///   onTap: () => selectItem(),
///   child: ListTile(title: Text('Item')),
/// )
/// ```
class HoverHighlightCard extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onSecondaryTap;
  final Color? highlightColor;
  
  const HoverHighlightCard({
    required this.child,
    this.onTap,
    this.onSecondaryTap,
    this.highlightColor,
    super.key,
  });
  
  @override
  State<HoverHighlightCard> createState() => _HoverHighlightCardState();
}

class _HoverHighlightCardState extends State<HoverHighlightCard> {
  bool _isHovered = false;
  
  @override
  Widget build(BuildContext context) {
    final isDesktop = ResponsiveValue.isDesktop(context);
    final defaultHighlightColor = CupertinoColors.systemGrey5.resolveFrom(context);
    final highlightColor = widget.highlightColor ?? defaultHighlightColor;
    
    if (!isDesktop) {
      return GestureDetector(
        onTap: widget.onTap,
        child: widget.child,
      );
    }
    
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        onSecondaryTap: widget.onSecondaryTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          color: _isHovered ? highlightColor : CupertinoColors.transparent,
          child: widget.child,
        ),
      ),
    );
  }
}

/// 悬停缩放效果
///
/// 悬停时轻微放大组件，提供视觉反馈。
///
/// 使用示例：
/// ```dart
/// HoverScale(
///   scale: 1.05,
///   onTap: () => performAction(),
///   child: Icon(CupertinoIcons.add),
/// )
/// ```
class HoverScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final Duration duration;
  
  const HoverScale({
    required this.child,
    this.onTap,
    this.scale = 1.05,
    this.duration = const Duration(milliseconds: 200),
    super.key,
  });
  
  @override
  State<HoverScale> createState() => _HoverScaleState();
}

class _HoverScaleState extends State<HoverScale> {
  bool _isHovered = false;
  
  @override
  Widget build(BuildContext context) {
    final isDesktop = ResponsiveValue.isDesktop(context);
    
    if (!isDesktop) {
      return GestureDetector(
        onTap: widget.onTap,
        child: widget.child,
      );
    }
    
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _isHovered ? widget.scale : 1.0,
          duration: widget.duration,
          curve: Curves.easeOut,
          child: widget.child,
        ),
      ),
    );
  }
}
