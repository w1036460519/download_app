import 'package:flutter/material.dart';

import 'animations.dart';

/// Material 风格通用选项选择页面
///
/// 点击设置行后 push 进入此页面，列表展示可选项，选中项右侧显示勾号。
/// 选中后自动 pop 回上一页并通过 [onSelected] 回调传递选中值。
class PickerPage<T> extends StatelessWidget {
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

  const PickerPage({
    super.key,
    required this.title,
    required this.items,
    required this.value,
    required this.labelBuilder,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView.builder(
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          final isSelected = item == value;
          return FadeSlideIn(
            delayMs: index * 40,
            offset: 8,
            duration: const Duration(milliseconds: 250),
            child: ListTile(
              title: Text(labelBuilder(item)),
              trailing: isSelected
                  ? Icon(
                      Icons.check,
                      color: Theme.of(context).colorScheme.primary,
                    )
                  : null,
              onTap: () {
                onSelected(item);
                Navigator.of(context).pop();
              },
            ),
          );
        },
      ),
    );
  }
}
