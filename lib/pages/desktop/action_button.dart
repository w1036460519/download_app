import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:path/path.dart' as p;

import '../../utils/app_colors.dart';
import 'name_tooltip.dart';

/// 两个列表只在点击时解析路径，避免构建任务行时读取 BT 文件明细。
class DesktopOpenAction {
  const DesktopOpenAction({required this.isDirectory, required this.resolvePath});

  final bool isDirectory;
  final String Function() resolvePath;
  static const icon = CupertinoIcons.folder;
  String get label => isDirectory ? '打开文件夹' : '打开文件';

  Widget button(BuildContext context) => DesktopActionButton(
    icon: icon,
    label: label,
    hoverColor: AppColors(context).action,
    onPressed: () => run(context),
  );

  Future<bool> _open(String path) async {
    if (Platform.isLinux) return (await Process.run('xdg-open', [path])).exitCode == 0;
    try {
      return await const MethodChannel('leopard/storage')
              .invokeMethod<bool>(isDirectory ? 'openFolder' : 'openFile', path) ==
          true;
    } on MissingPluginException {
      // 热重载无法更新旧版 macOS Runner 的原生通道。只在缺少方法时回退，避免重复打开。
      if (!Platform.isMacOS) rethrow;
      final result = await Process.run('/usr/bin/open', [path]);
      if (result.exitCode != 0) rethrow;
      return true;
    }
  }

  Future<void> run(BuildContext context) async {
    var message = isDirectory ? '无法打开文件夹，请检查目录是否存在或有访问权限' : '无法打开文件，请检查文件和默认应用';
    try {
      final path = resolvePath();
      if (!p.isAbsolute(path)) {
        message = '路径无效，请刷新列表后重试';
      } else if (await _open(path)) {
        return;
      }
    } on MissingPluginException {
      message = '当前版本缺少打开接口，请停止调试并重新编译运行';
    } on PlatformException catch (error) {
      if (error.message?.isNotEmpty == true) message = error.message!;
    } on ProcessException catch (error) {
      message = Platform.isMacOS ? '请停止调试并重新编译 macOS 应用' : '系统无法启动默认应用';
      debugPrint('$label失败 $error');
    } on Exception catch (error) {
      debugPrint('$label失败 $error');
    }
    if (context.mounted) GlassToast.show(context, message: message, type: GlassToastType.error);
  }
}

class DesktopActionButton extends StatefulWidget {
  static const double size = 34;
  const DesktopActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.hoverColor,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final Color hoverColor;
  final VoidCallback? onPressed;

  @override
  State<DesktopActionButton> createState() => _DesktopActionButtonState();
}

class _DesktopActionButtonState extends State<DesktopActionButton> {
  bool hovered = false;
  int? pressedPointer;

  void _release(PointerEvent event) {
    if (event.pointer == pressedPointer) setState(() => pressedPointer = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors(context);
    final enabled = widget.onPressed != null;
    final pressed = enabled && pressedPointer != null;
    final highlighted = enabled && hovered;
    final iconColor = !enabled
        ? c.disabled
        : pressed
        ? Color.lerp(widget.hoverColor, CupertinoColors.black, .2)
        : highlighted
        ? widget.hoverColor
        : c.secondary;
    final button = CupertinoButton(
      minimumSize: const Size.square(DesktopActionButton.size),
      padding: EdgeInsets.zero,
      pressedOpacity: 1,
      mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onPressed: widget.onPressed,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: enabled
            ? (event) {
                if (event.buttons == kPrimaryButton) setState(() => pressedPointer = event.pointer);
              }
            : null,
        onPointerUp: _release,
        onPointerCancel: _release,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: DesktopActionButton.size,
          height: DesktopActionButton.size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            color: c.label.withValues(
              alpha: pressed
                  ? .18
                  : highlighted
                  ? .10
                  : 0,
            ),
          ),
          child: Icon(widget.icon, size: 18, color: iconColor, semanticLabel: widget.label),
        ),
      ),
    );
    if (!enabled) return button;
    return MouseRegion(
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() => hovered = false),
      child: DesktopNameTooltip.action(key: ValueKey(widget.label), message: widget.label, child: button),
    );
  }
}
