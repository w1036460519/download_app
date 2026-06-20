# Cupertino 跨平台适配指南

## 📱 概述

本项目已实现基于纯 Cupertino 组件的跨平台适配方案,支持**移动端**(iOS/Android)和**桌面端**(macOS/Windows/Linux)的统一代码库。

### 核心特性

- ✅ **三级响应式布局**: 移动端(<600px) / 平板端(600-900px) / 桌面端(>=900px)
- ✅ **自适应组件**: 按钮、表单、列表等根据平台自动调整尺寸和交互
- ✅ **悬停效果**: 桌面端支持鼠标悬停反馈,移动端自动降级
- ✅ **统一视觉风格**: 所有平台保持 iOS/Cupertino 设计风格

---

## 🏗️ 架构设计

### 断点系统

```dart
ScreenBreakpoints.mobile  = 600px   // 手机
ScreenBreakpoints.tablet  = 900px   // 平板
// >= 900px               // 桌面
```

### 布局策略

| 屏幕类型 | 导航方式 | 侧边栏宽度 | 特点 |
|---------|---------|----------|------|
| **移动端** | 底部 TabBar | 无 | 全屏内容,触摸优化 |
| **平板端** | 窄侧边栏 | 220px | 平衡空间利用 |
| **桌面端** | 宽侧边栏 | 280px | 多列布局,鼠标优化 |

---

## 📦 核心组件

### 1. ResponsiveBuilder - 响应式构建器

```dart
ResponsiveBuilder(
  builder: (context, screenType) {
    switch (screenType) {
      case ScreenType.mobile:
        return MobileLayout();
      case ScreenType.tablet:
        return TabletLayout();
      case ScreenType.desktop:
        return DesktopLayout();
    }
  },
)
```

### 2. AdaptiveCupertinoButton - 自适应按钮

```dart
// 自动调整尺寸: 移动端 44px, 桌面端 32px
AdaptiveCupertinoButton.filled(
  text: '开始下载',
  onPressed: () => startDownload(),
)
```

### 3. HoverEffect - 悬停效果

```dart
// 桌面端显示悬停态,移动端仅响应点击
HoverEffect(
  onTap: () => openTask(),
  onSecondaryTap: () => showContextMenu(),  // 右键菜单
  child: TaskListItem(),
)
```

### 4. AdaptiveCupertinoSwitch - 自适应开关

```dart
// 自动调整尺寸: 移动端标准尺寸, 桌面端缩小 15%
AdaptiveCupertinoSwitch(
  value: isEnabled,
  onChanged: (value) => setState(() => isEnabled = value),
)
```

### 5. ResponsiveValue - 响应式值选择

```dart
// 根据屏幕类型返回不同字体大小
fontSize: ResponsiveValue.select(
  context,
  mobile: 16.0,
  tablet: 15.0,
  desktop: 14.0,
),

// 判断当前设备类型
if (ResponsiveValue.isDesktop(context)) {
  // 桌面端逻辑
}
```

### 6. AdaptiveSpacing & AdaptiveFontSize

```dart
// 自适应间距
padding: EdgeInsets.all(AdaptiveSpacing.md(context)),

// 自适应字体
style: TextStyle(fontSize: AdaptiveFontSize.medium(context)),
```

---

## 🎨 已适配的页面

### DownloadManagerPage

- **移动端**: 底部 TabBar + 全屏任务列表
- **平板端**: 220px 侧边栏 + 主内容区
- **桌面端**: 280px 侧边栏 + 主内容区(可扩展详情面板)

### SettingsPage

- **主题选择**: 
  - 移动端 → Picker 页面跳转
  - 桌面端 → SegmentedControl 内联切换
- **表单控件**: 
  - 移动端 → 44px 高度,宽松间距
  - 桌面端 → 32px 高度,紧凑间距

---

## 🔧 开发规范

### 1. 布局适配

```dart
// ❌ 错误: 硬编码尺寸
Container(width: 300, height: 50)

// ✅ 正确: 使用响应式值
Container(
  width: ResponsiveValue.isDesktop(context) ? 280 : 220,
  height: AdaptiveSpacing.xl(context),
)
```

### 2. 交互优化

```dart
// ❌ 错误: 忽略平台差异
GestureDetector(onTap: handler, child: widget)

// ✅ 正确: 使用悬停组件
HoverEffect(
  onTap: handler,
  onSecondaryTap: rightClickHandler,  // 桌面端右键
  child: widget,
)
```

### 3. 字体和间距

```dart
// ❌ 错误: 固定字体大小
TextStyle(fontSize: 16)

// ✅ 正确: 自适应字体
TextStyle(fontSize: AdaptiveFontSize.medium(context))
```

---

## 🧪 测试清单

### 多尺寸屏幕测试

#### 移动端 (<600px)
- [ ] iPhone SE (375x667)
- [ ] iPhone 14 (390x844)
- [ ] Android 小屏 (360x640)
- [ ] 底部 TabBar 正常显示
- [ ] 触摸区域 >= 44px
- [ ] 设置页使用 Picker 跳转

#### 平板端 (600-900px)
- [ ] iPad Mini (768x1024)
- [ ] iPad Air (820x1180)
- [ ] 侧边栏宽度 220px
- [ ] 内容区充分利用空间

#### 桌面端 (>=900px)
- [ ] MacBook Air (1440x900)
- [ ] iMac (2560x1440)
- [ ] Windows 1920x1080
- [ ] 侧边栏宽度 280px
- [ ] 悬停效果正常
- [ ] 右键菜单可用
- [ ] SegmentedControl 显示

### 交互测试

- [ ] 按钮点击反馈(移动端按压/桌面端悬停)
- [ ] 列表项长按(移动)/右键(桌面)
- [ ] 表单输入框焦点管理
- [ ] 对话框弹出位置合理
- [ ] 滚动流畅度(60fps)

### 功能回归测试

- [ ] 添加下载任务
- [ ] 暂停/恢复/删除任务
- [ ] 批量操作
- [ ] 设置修改持久化
- [ ] 主题切换
- [ ] 代理配置

---

## 🚀 性能优化建议

### 1. 减少不必要的 rebuild

```dart
// 使用 const 构造函数
const Text('固定文本')

// 提取子组件为独立 Widget
class TaskListItem extends StatelessWidget { ... }
```

### 2. 懒加载列表

```dart
ListView.builder(
  itemCount: tasks.length,
  itemBuilder: (context, index) => TaskListItem(task: tasks[index]),
)
```

### 3. 避免在 build 中执行耗时操作

```dart
// ❌ 错误
Widget build(BuildContext context) {
  final data = computeExpensiveData();  // 每次 build 都计算
  return Text(data);
}

// ✅ 正确
@override
void initState() {
  super.initState();
  _data = computeExpensiveData();  // 只计算一次
}
```

---

## 📝 迁移指南(旧代码适配)

### 步骤 1: 替换 LayoutBuilder

```dart
// 旧代码
LayoutBuilder(
  builder: (context, constraints) {
    final isWide = constraints.maxWidth >= 768;
    return isWide ? WideLayout() : NarrowLayout();
  },
)

// 新代码
ResponsiveBuilder(
  builder: (context, screenType) {
    switch (screenType) {
      case ScreenType.mobile: return MobileLayout();
      case ScreenType.tablet: return TabletLayout();
      case ScreenType.desktop: return DesktopLayout();
    }
  },
)
```

### 步骤 2: 替换硬编码尺寸

```dart
// 旧代码
SizedBox(height: 44)
Padding(padding: EdgeInsets.all(16))
TextStyle(fontSize: 16)

// 新代码
SizedBox(height: ResponsiveValue.isDesktop(context) ? 32 : 44)
Padding(padding: EdgeInsets.all(AdaptiveSpacing.md(context)))
TextStyle(fontSize: AdaptiveFontSize.medium(context))
```

### 步骤 3: 添加悬停支持

```dart
// 旧代码
GestureDetector(onTap: handler, child: widget)

// 新代码
HoverEffect(
  onTap: handler,
  onSecondaryTap: rightClickHandler,
  child: widget,
)
```

---

## 🐛 常见问题

### Q1: 为什么桌面端按钮太小?

**A**: 检查是否使用了 `AdaptiveCupertinoButton`,它会自动调整为 32px(桌面)或 44px(移动)。

### Q2: 悬停效果不生效?

**A**: 确保窗口宽度 >= 900px,`HoverEffect` 仅在桌面端激活。

### Q3: 如何自定义断点?

**A**: 修改 `lib/utils/responsive_layout.dart` 中的 `ScreenBreakpoints` 常量。

### Q4: 平板端布局不合适?

**A**: 调整 `_buildTabletLayout()` 中的侧边栏宽度(默认 220px)。

---

## 📚 相关文档

- [Flutter Cupertino 组件文档](https://api.flutter.dev/flutter/cupertino/cupertino-library.html)
- [Apple Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/)
- [响应式设计最佳实践](https://docs.flutter.dev/ui/layout/adaptive-responsive)

---

## 🔄 未来规划

- [ ] 添加键盘快捷键支持(桌面端)
- [ ] 实现拖拽排序功能
- [ ] 支持自定义主题色
- [ ] 添加动画过渡效果
- [ ] 优化大屏多窗口支持

---

**最后更新**: 2026-06-19  
**维护者**: Download App Team
