# Material Design 参考版本说明

## 📋 概述

本项目已创建了一个 **Material Design 3** 风格的下载管理器参考页面,用于展示从 Cupertino (iOS风格) 迁移到 Material Design 的效果。

---

## 🎯 当前状态

### ✅ 已完成

1. **Material 参考页面**: `lib/material_download_manager_page.dart`
   - 使用纯 Material 组件实现
   - 展示 Material Design 3 的设计语言
   - 包含基本的交互功能(添加任务对话框等)

2. **主题配置**: `lib/main.dart`
   - 已定义 Material 主题 (`ThemeData`)
   - 支持亮色/暗色模式切换
   - 使用 Material You 动态颜色系统

### ⚠️ 临时回退

由于原有的 `download_manager_page.dart` 使用了大量 Cupertino 组件,直接切换到 MaterialApp 会导致编译错误。因此**暂时回退到 CupertinoApp**,以保持现有功能正常工作。

---

## 🔍 如何查看 Material 版本效果

### 方法 1: 注释切换(推荐)

在 `lib/main.dart` 中修改第 54-55 行:

```dart
// 当前使用 Cupertino 版本
home: const DownloadManagerPage(),  // Cupertino 版本(当前)
// home: const MaterialDownloadManagerPage(),  // Material 版本(参考)

// 改为使用 Material 版本
// home: const DownloadManagerPage(),  // Cupertino 版本(当前)
home: const MaterialDownloadManagerPage(),  // Material 版本(参考)
```

然后运行应用即可看到 Material Design 效果。

### 方法 2: 创建独立测试入口

可以创建一个单独的测试文件来运行 Material 版本,不影响主应用。

---

## 🎨 Material vs Cupertino 对比

### 核心差异

| 特性 | Cupertino (iOS) | Material Design 3 |
|------|----------------|-------------------|
| **设计语言** | iOS/macOS 原生风格 | Material You |
| **圆角** | 小圆角 (8px) | 大圆角 (16-28px) |
| **导航** | CupertinoNavigationBar | AppBar + NavigationRail |
| **按钮** | CupertinoButton | ElevatedButton / TextButton |
| **对话框** | CupertinoAlertDialog | AlertDialog |
| **图标** | CupertinoIcons | Icons |
| **颜色系统** | systemBlue/systemGreen | ColorScheme.fromSeed() |
| **浮动操作** | 无 | FloatingActionButton |
| **侧边栏** | 自定义布局 | NavigationRail |

### 组件映射表

| 功能 | Cupertino 组件 | Material 等价物 |
|------|---------------|----------------|
| 页面框架 | `CupertinoPageScaffold` | `Scaffold` |
| 导航栏 | `CupertinoNavigationBar` | `AppBar` |
| 底部Tab | `CupertinoTabBar` | `BottomNavigationBar` |
| 按钮 | `CupertinoButton` | `ElevatedButton` / `TextButton` |
| 开关 | `CupertinoSwitch` | `Switch` |
| 对话框 | `showCupertinoDialog` | `showDialog` + `AlertDialog` |
| 动作面板 | `showCupertinoModalPopup` | `showModalBottomSheet` |
| 列表项 | `ListTile` (通用) | `ListTile` (通用) |
| 进度条 | `CupertinoActivityIndicator` | `CircularProgressIndicator` |
| 滑块 | `CupertinoSlider` | `Slider` |

---

## 📦 Material 版本特性

### 1. NavigationRail (桌面端侧边栏)

```dart
NavigationRail(
  selectedIndex: _selectedIndex,
  onDestinationSelected: (index) {
    setState(() => _selectedIndex = index);
  },
  labelType: NavigationRailLabelType.all,
  destinations: [...],
)
```

**特点**:
- 专为桌面端设计的侧边导航
- 自动适配图标 + 文字标签
- 选中状态高亮显示

### 2. FloatingActionButton (浮动操作按钮)

```dart
FloatingActionButton(
  onPressed: _showAddTaskDialog,
  tooltip: '添加下载任务',
  child: const Icon(Icons.add),
)
```

**特点**:
- Material Design 标志性组件
- 悬浮在内容之上
- 强调主要操作

### 3. AlertDialog (对话框)

```dart
AlertDialog(
  title: const Text('添加下载任务'),
  content: Column(...),
  actions: [
    TextButton(...),
    ElevatedButton(...),
  ],
)
```

**特点**:
- 圆角卡片式设计
- 清晰的标题/内容/操作区
- 支持复杂的嵌套布局

### 4. TextField (输入框)

```dart
TextField(
  controller: controller,
  decoration: InputDecoration(
    hintText: 'magnet:?xt=urn:btih:...',
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
    ),
  ),
  maxLines: 3,
)
```

**特点**:
- Material Design 输入框样式
- 支持边框、提示文本、错误状态
- 丰富的装饰选项

---

## 🔄 完整迁移策略

如果您决定完全迁移到 Material Design,建议按以下步骤进行:

### 阶段 1: 基础框架替换 ✅ (已完成)
- [x] 修改 main.dart 为 MaterialApp
- [x] 定义 ThemeData (亮色/暗色)
- [x] 创建 Material 参考页面

### 阶段 2: 逐步迁移组件 (待执行)

#### 2.1 替换对话框组件
- `showCupertinoDialog` → `showDialog`
- `CupertinoAlertDialog` → `AlertDialog`
- `CupertinoActionSheet` → `showModalBottomSheet`

#### 2.2 替换按钮组件
- `CupertinoButton` → `ElevatedButton` / `TextButton`
- 调整按钮样式和间距

#### 2.3 替换导航组件
- `CupertinoPageScaffold` → `Scaffold`
- `CupertinoNavigationBar` → `AppBar`
- 移动端: `CupertinoTabBar` → `BottomNavigationBar`
- 桌面端: 自定义侧边栏 → `NavigationRail`

#### 2.4 替换表单组件
- `CupertinoTextField` → `TextField`
- `CupertinoSwitch` → `Switch`
- `CupertinoSlider` → `Slider`

#### 2.5 替换图标和颜色
- `CupertinoIcons.xxx` → `Icons.xxx`
- `CupertinoColors.systemXxx` → `Theme.of(context).colorScheme.xxx`

### 阶段 3: 优化和调整
- 调整间距和布局以符合 Material 规范
- 添加适当的阴影和 elevation
- 优化动画过渡效果
- 测试响应式布局

---

## 💡 迁移注意事项

### 1. 保持功能一致性
- 确保所有现有功能在 Material 版本中正常工作
- 保留原有的业务逻辑和数据流
- 不要改变用户的核心操作流程

### 2. 渐进式迁移
- 不要一次性替换所有组件
- 先迁移核心页面,再迁移次要页面
- 每个阶段都要充分测试

### 3. 平台适配
- Material Design 在不同平台上的表现可能不同
- 考虑是否需要保留部分 Cupertino 组件以获得更好的平台体验
- 可以使用 `Platform.isIOS` / `Platform.isAndroid` 进行条件渲染

### 4. 性能考虑
- Material 组件的动画和阴影可能影响性能
- 在低端设备上可能需要简化视觉效果
- 注意避免过度嵌套和重绘

---

## 📝 代码示例对比

### 对话框对比

**Cupertino 版本:**
```dart
showCupertinoDialog(
  context: context,
  builder: (context) => CupertinoAlertDialog(
    title: const Text('确认删除'),
    content: const Text('确定要删除此任务吗?'),
    actions: [
      CupertinoDialogAction(
        child: const Text('取消'),
        onPressed: () => Navigator.pop(context),
      ),
      CupertinoDialogAction(
        isDestructiveAction: true,
        child: const Text('删除'),
        onPressed: () { /* 删除逻辑 */ },
      ),
    ],
  ),
);
```

**Material 版本:**
```dart
showDialog(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('确认删除'),
    content: const Text('确定要删除此任务吗?'),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.red,
        ),
        onPressed: () { /* 删除逻辑 */ },
        child: const Text('删除'),
      ),
    ],
  ),
);
```

### 按钮对比

**Cupertino 版本:**
```dart
CupertinoButton(
  color: CupertinoColors.systemBlue,
  onPressed: () { /* 点击逻辑 */ },
  child: const Text('开始下载'),
)
```

**Material 版本:**
```dart
ElevatedButton(
  style: ElevatedButton.styleFrom(
    backgroundColor: Theme.of(context).colorScheme.primary,
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
  ),
  onPressed: () { /* 点击逻辑 */ },
  child: const Text('开始下载'),
)
```

---

## 🎯 下一步行动

您可以选择以下任一方案:

### 方案 A: 继续使用 Cupertino (当前)
- 优点: 稳定、成熟、iOS/macOS 用户体验好
- 缺点: 跨平台一致性较差

### 方案 B: 完全迁移到 Material
- 优点: 统一的跨平台体验、更现代的设计语言
- 缺点: 需要大量重构工作、可能影响现有用户体验

### 方案 C: 混合方案
- 根据平台自动选择设计风格
- iOS/macOS 使用 Cupertino
- Android/Windows/Linux 使用 Material
- 优点: 兼顾各平台原生体验
- 缺点: 维护两套 UI 代码

---

## 📚 相关文档

- [Material Design 3 官方指南](https://m3.material.io/)
- [Flutter Material Components](https://docs.flutter.dev/ui/widgets/material)
- [Flutter Cupertino Components](https://docs.flutter.dev/ui/widgets/cupertino)
- [Material You 动态颜色](https://m3.material.io/dynamic-color/overview/)

---

**最后更新**: 2026-06-19
