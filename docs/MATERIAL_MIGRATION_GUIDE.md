# Material Design 迁移参考指南

## 📋 概述

本文档提供从 Cupertino (iOS风格) 到 Material Design 3 的迁移参考。

当前项目包含两个版本的下载管理页面:
- **Cupertino 版本**: `lib/download_manager_page.dart` (原有版本)
- **Material 版本**: `lib/material_download_manager_page.dart` (参考示例)

---

## 🎨 视觉效果对比

### Cupertino 风格 (原有)

```
特点:
- iOS/macOS 原生外观
- 圆角按钮和列表
- 系统蓝色 (systemBlue)
- 简洁的导航栏
- 底部 TabBar (移动端)

组件:
- CupertinoPageScaffold
- CupertinoNavigationBar
- CupertinoButton
- CupertinoSwitch
- CupertinoIcons
```

### Material Design 3 (新)

```
特点:
- Material You 设计语言
- 更大的圆角 (28dp)
- 动态颜色系统
- 丰富的阴影和 elevation
- NavigationRail/FAB

组件:
- Scaffold
- AppBar
- ElevatedButton/TextButton
- Switch
- Icons
- NavigationRail
- FloatingActionButton
```

---

## 🔧 组件映射关系

### 基础组件

| Cupertino | Material | 说明 |
|-----------|----------|------|
| `CupertinoApp` | `MaterialApp` | 应用入口 |
| `CupertinoThemeData` | `ThemeData` | 主题配置 |
| `CupertinoPageScaffold` | `Scaffold` | 页面框架 |
| `CupertinoNavigationBar` | `AppBar` | 顶部导航栏 |

### 按钮组件

| Cupertino | Material | 说明 |
|-----------|----------|------|
| `CupertinoButton` | `ElevatedButton` | 填充按钮 |
| `CupertinoButton` (无背景) | `TextButton` | 文本按钮 |
| `CupertinoButton.filled` | `FilledButton` | 填充按钮(M3) |

### 输入组件

| Cupertino | Material | 说明 |
|-----------|----------|------|
| `CupertinoTextField` | `TextField` | 文本输入框 |
| `CupertinoSwitch` | `Switch` | 开关控件 |
| `CupertinoSlider` | `Slider` | 滑块控件 |

### 对话框

| Cupertino | Material | 说明 |
|-----------|----------|------|
| `showCupertinoDialog` | `showDialog` | 显示对话框 |
| `CupertinoAlertDialog` | `AlertDialog` | 警告对话框 |
| `CupertinoActionSheet` | `showModalBottomSheet` + `ListView` | 操作表 |
| `CupertinoDialogAction` | `TextButton` / `ElevatedButton` | 对话框按钮 |

### 图标

| Cupertino | Material | 说明 |
|-----------|----------|------|
| `CupertinoIcons.settings` | `Icons.settings` | 设置图标 |
| `CupertinoIcons.add` | `Icons.add` | 添加图标 |
| `CupertinoIcons.download` | `Icons.download` | 下载图标 |

### 颜色

| Cupertino | Material | 说明 |
|-----------|----------|------|
| `CupertinoColors.systemBlue` | `Colors.blue` | 系统蓝色 |
| `CupertinoColors.systemGrey` | `Colors.grey` | 系统灰色 |
| `CupertinoColors.systemGreen` | `Colors.green` | 系统绿色 |
| `color.withValues(alpha: 0.15)` | `color.withValues(alpha: 0.15)` | 透明度(相同API) |

---

## 📝 代码示例对比

### 1. 应用入口

#### Cupertino
```dart
return CupertinoApp(
  title: '下载管理',
  theme: CupertinoThemeData(
    brightness: Brightness.light,
    primaryColor: CupertinoColors.systemBlue,
  ),
  home: const DownloadManagerPage(),
);
```

#### Material
```dart
return MaterialApp(
  title: '下载管理',
  theme: ThemeData(
    brightness: Brightness.light,
    primaryColor: Colors.blue,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Colors.blue,
      brightness: Brightness.light,
    ),
    useMaterial3: true,
  ),
  home: const MaterialDownloadManagerPage(),
);
```

### 2. 页面框架

#### Cupertino
```dart
return CupertinoPageScaffold(
  navigationBar: CupertinoNavigationBar(
    middle: const Text('下载管理器'),
  ),
  child: SafeArea(
    child: Row(...),
  ),
);
```

#### Material
```dart
return Scaffold(
  appBar: AppBar(
    title: const Text('下载管理器'),
    elevation: 0,
  ),
  body: Row(...),
);
```

### 3. 侧边栏导航

#### Cupertino (自定义)
```dart
SizedBox(
  width: 260,
  child: Column(
    children: [
      GestureDetector(
        onTap: () => setState(() => _selectedIndex = 0),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? Colors.green.withValues(alpha: 0.15) : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(...),
        ),
      ),
    ],
  ),
);
```

#### Material (NavigationRail)
```dart
NavigationRail(
  selectedIndex: _selectedIndex,
  onDestinationSelected: (index) {
    setState(() => _selectedIndex = index);
  },
  labelType: NavigationRailLabelType.all,
  destinations: List.generate(
    labels.length,
    (index) => NavigationRailDestination(
      icon: Icon(icons[index]),
      label: Text(labels[index]),
    ),
  ),
);
```

### 4. 浮动按钮

#### Cupertino
```dart
Positioned(
  right: 16,
  bottom: 16,
  child: CupertinoButton.filled(
    onPressed: _showAddTaskSheet,
    child: const Icon(CupertinoIcons.add, size: 20),
  ),
);
```

#### Material (FAB)
```dart
floatingActionButton: FloatingActionButton(
  onPressed: _showAddTaskDialog,
  tooltip: '添加下载任务',
  child: const Icon(Icons.add),
),
```

### 5. 对话框

#### Cupertino
```dart
showCupertinoDialog(
  context: context,
  builder: (context) => CupertinoAlertDialog(
    title: const Text('错误'),
    content: Text(message),
    actions: [
      CupertinoDialogAction(
        onPressed: () => Navigator.pop(context),
        child: const Text('确定'),
      ),
    ],
  ),
);
```

#### Material
```dart
showDialog(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('错误'),
    content: Text(message),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('确定'),
      ),
    ],
  ),
);
```

### 6. 操作表

#### Cupertino
```dart
showCupertinoModalPopup<void>(
  context: context,
  builder: (context) => CupertinoActionSheet(
    title: const Text('添加下载任务'),
    message: const Text('选择添加方式'),
    actions: [
      CupertinoActionSheetAction(
        onPressed: () => {...},
        child: const Text('磁力链接'),
      ),
    ],
    cancelButton: CupertinoActionSheetAction(
      isDestructiveAction: true,
      onPressed: () => Navigator.pop(context),
      child: const Text('取消'),
    ),
  ),
);
```

#### Material
```dart
showDialog(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('添加下载任务'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.link),
          title: const Text('磁力链接'),
          onTap: () => {...},
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
    ],
  ),
);
```

---

## 🚀 迁移步骤建议

### 阶段 1: 基础框架 (已完成 ✅)
- [x] 修改 `main.dart` 使用 `MaterialApp`
- [x] 配置 Material Design 3 主题
- [x] 创建参考示例页面

### 阶段 2: 核心页面迁移
1. **替换页面框架**
   - `CupertinoPageScaffold` → `Scaffold`
   - `CupertinoNavigationBar` → `AppBar`

2. **替换导航组件**
   - 自定义侧边栏 → `NavigationRail` (桌面端)
   - 底部 TabBar → `NavigationBar` (移动端)

3. **替换按钮**
   - `CupertinoButton` → `ElevatedButton` / `TextButton`
   - 浮动按钮 → `FloatingActionButton`

4. **替换对话框**
   - `showCupertinoDialog` → `showDialog`
   - `CupertinoAlertDialog` → `AlertDialog`
   - `CupertinoActionSheet` → `AlertDialog` + `ListTile`

5. **替换图标**
   - `CupertinoIcons.*` → `Icons.*`

6. **替换颜色**
   - `CupertinoColors.system*` → `Colors.*`

### 阶段 3: 细节优化
- 调整间距和圆角符合 Material Design 规范
- 添加适当的 elevation 和阴影
- 优化动画效果
- 测试响应式布局

### 阶段 4: 清理工作
- 移除不再使用的 `components/animations.dart` 中的 Cupertino 依赖
- 更新相关文档
- 代码审查和优化

---

## 📊 工作量评估

| 模块 | 复杂度 | 预计工时 |
|------|--------|---------|
| 基础框架 | 低 | 已完成 |
| 页面框架替换 | 中 | 2-3 小时 |
| 导航组件替换 | 中 | 2-3 小时 |
| 按钮和交互替换 | 中 | 3-4 小时 |
| 对话框替换 | 低 | 1-2 小时 |
| 图标和颜色替换 | 低 | 1 小时 |
| 细节优化 | 中 | 2-3 小时 |
| **总计** | - | **11-16 小时** |

---

## ⚠️ 注意事项

### 1. 兼容性
- Material 主题与 Cupertino 组件混用会导致样式异常
- 必须完全替换所有 Cupertino 组件后才能正常使用 Material 主题

### 2. 响应式布局
- `NavigationRail` 仅适合桌面端/平板端
- 移动端应使用 `NavigationBar` (底部导航)
- 需要使用 `LayoutBuilder` 或 `ResponsiveValue` 进行适配

### 3. 动画组件
- `components/animations.dart` 中使用了 `CupertinoColors`
- 需要适配为 Material 颜色或使用 `Theme.of(context).colorScheme`

### 4. 测试覆盖
- 迁移后需要全面测试所有功能
- 特别注意深色主题下的显示效果
- 测试不同屏幕尺寸的响应式布局

---

## 🎯 下一步行动

### 选项 A: 继续使用 Cupertino (推荐短期)
```dart
// main.dart
home: const DownloadManagerPage(),  // 切换回 Cupertino 版本
```

**优点**:
- 稳定可靠
- 无需大量重构
- 保持现有功能

**缺点**:
- 无法使用 Material Design 特性
- 跨平台一致性较差

### 选项 B: 逐步迁移到 Material (推荐长期)
1. 先在一个独立分支上试验
2. 按模块逐步替换组件
3. 每完成一个模块就测试验证
4. 最终合并到主分支

**优点**:
- 现代化的 UI/UX
- 更好的跨平台一致性
- 支持 Material You 动态颜色

**缺点**:
- 需要大量重构工作
- 可能引入新的 bug
- 需要充分测试

### 选项 C: 混合方案 (不推荐)
同时保留两个版本,根据平台选择:
- macOS/iOS → Cupertino
- Android/Web → Material

**缺点**:
- 维护成本高
- 代码重复
- 用户体验不一致

---

## 📚 参考资料

- [Material Design 3 官方文档](https://m3.material.io/)
- [Flutter Material Components](https://docs.flutter.dev/ui/widgets/material)
- [Migration Guide: Cupertino to Material](https://docs.flutter.dev/ui/design/material-design/cupertino-to-material)

---

## 💡 总结

Material Design 3 提供了更现代化、更一致的跨平台体验,但迁移需要投入较多精力。建议:

1. **短期**: 继续使用稳定的 Cupertino 版本
2. **中期**: 在新功能中使用 Material 组件
3. **长期**: 规划完整的 Material Design 迁移

当前已创建的 `material_download_manager_page.dart` 可作为参考,帮助您了解 Material Design 的实现方式。
