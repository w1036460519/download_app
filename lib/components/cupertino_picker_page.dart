import 'package:flutter/cupertino.dart';

import 'animations.dart';

/// iOS 风格选项选择页面
///
/// 点击设置行后 push 进入此页面，列表展示可选项，选中项右侧显示勾号。
/// 选中后自动 pop 回上一页并通过 [onSelected] 回调传递选中值。
///
/// 使用 [CupertinoListSection] + [CupertinoListTile] 构建，不自定义样式。
///
/// 典型用法：
/// ```dart
/// Navigator.push(context, CupertinoPageRoute(
///   builder: (_) => CupertinoPickerPage<AppThemeMode>(
///     title: '主题风格',
///     items: AppThemeMode.values,
///     value: currentMode,
///     labelBuilder: (m) => m.description,
///     onSelected: (m) => setState(() => mode = m),
///   ),
/// ));
/// ```
class CupertinoPickerPage<T> extends StatelessWidget {
  /// 页面标题
  final String title;

  /// 可选项列表
  final List<T> items;

  /// 当前选中值
  final T value;

  /// 从枚举值生成显示文本
  final String Function(T) labelBuilder;

  /// 选中项变更回调（pop 前触发）
  final ValueChanged<T> onSelected;

  const CupertinoPickerPage({
    super.key,
    required this.title,
    required this.items,
    required this.value,
    required this.labelBuilder,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(middle: Text(title)),
      child: SafeArea(
        child: ListView(
          children: [
            CupertinoListSection.insetGrouped(
              children: items.asMap().entries.map((entry) {
                final index = entry.key;
                final item = entry.value;
                final isSelected = item == value;
                return FadeSlideIn(
                  delayMs: index * 40,
                  offset: 8,
                  duration: const Duration(milliseconds: 250),
                  child: CupertinoListTile(
                    title: Text(labelBuilder(item)),
                    trailing: isSelected
                        ? Icon(
                            CupertinoIcons.checkmark,
                            color: CupertinoColors.activeBlue.resolveFrom(
                              context,
                            ),
                          )
                        : null,
                    onTap: () {
                      onSelected(item);
                      Navigator.of(context).pop();
                    },
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}
