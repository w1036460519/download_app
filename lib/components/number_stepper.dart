import 'package:material_ui/material_ui.dart';

/// 数字步进器组件
///
/// 类似购物车的数量增减控件，适用于少量离散数值场景（如 1-10）。
/// 左右各一个按钮，中间显示当前值。
class NumberStepper extends StatelessWidget {
  /// 当前值
  final int value;

  /// 最小值
  final int min;

  /// 最大值
  final int max;

  /// 值变更回调
  final ValueChanged<int> onChanged;

  const NumberStepper({
    super.key,
    required this.value,
    this.min = 1,
    this.max = 10,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final canDecrement = value > min;
    final canIncrement = value < max;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 减少按钮
        IconButton(
          onPressed: canDecrement ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove, size: 20),
          color: colorScheme.primary,
        ),
        // 当前值
        SizedBox(
          width: 44,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: colorScheme.primary,
            ),
          ),
        ),
        // 增加按钮
        IconButton(
          onPressed: canIncrement ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add, size: 20),
          color: colorScheme.primary,
        ),
      ],
    );
  }
}
