# Material → Cupertino 组件迁移记录

## download_manager_page.dart 待修改清单

### 1. 对话框组件 (L362-393)
- `showDialog` → `showCupertinoDialog`
- `AlertDialog` → `CupertinoAlertDialog`
- `TextButton` → `CupertinoDialogAction`
- `FilledButton` → `CupertinoDialogAction(isDestructiveAction: true)`
- `Theme.of(context).colorScheme.error` → `CupertinoColors.systemRed`

### 2. 布局组件 (L573-589)
- `Scaffold` → `CupertinoPageScaffold`
- `VerticalDivider` → 自定义 `Container(width: 1, color: CupertinoColors.separator)`
- `floatingActionButton` → 移除(Cupertino 无此概念)

### 3. 移动端布局 (L596-661)
- `Scaffold` → `CupertinoPageScaffold`
- `TextButton.icon` → `CupertinoButton` + `Row`
- `Icons.arrow_back_ios` → `CupertinoIcons.back`
- `Theme.of(context).colorScheme` → `CupertinoTheme.of(context)`

### 4. 底部筛选栏 (L663-711)
- `SegmentedButton` → `CupertinoSegmentedControl`
- `IconButton` → `CupertinoButton`
- `Icons.settings_outlined` → `CupertinoIcons.settings`
- `Theme.of(context).colorScheme` → Cupertino 颜色系统

### 5. 侧边栏 (L713-800)
- `Theme.of(context).colorScheme` → Cupertino 颜色系统
- `Divider` → 自定义 `Container`
- `InkWell` → `GestureDetector`
- `Icons.settings` → `CupertinoIcons.settings`

### 6. 统计卡片 (L845-894)
- `Card` → `Container` + `BoxDecoration`
- `ColorScheme` → Cupertino 颜色

## 核心原则
1. 所有 `Theme.of(context).colorScheme.xxx` 改为 `CupertinoColors.xxx.resolveFrom(context)`
2. 所有 Material 对话框改为 Cupertino 对话框
3. 所有 `Divider`/`VerticalDivider` 改为自定义 `Container`
4. 所有 `Scaffold` 改为 `CupertinoPageScaffold`
5. 所有 `Icons.xxx` 改为 `CupertinoIcons.xxx`
