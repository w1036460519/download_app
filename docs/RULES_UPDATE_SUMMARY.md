# download_app 规则更新总结

## 📋 更新概述

为 download_app 项目新增两条核心开发规范，提升代码质量和用户体验。

---

## ✅ 新增规则

### 规则 1: 组件版本兼容性规范

**文件**: `.qoder/rules/component-version-compatibility.md`

**触发条件**: 涉及 download_app UI 开发时自动加载

**核心要点**:

1. **版本检查流程**
   - 使用前确认项目 Flutter 版本（查看 `pubspec.yaml`）
   - 运行 `flutter analyze` 检查弃用警告
   - 查阅官方文档验证 API 稳定性

2. **常见弃用 API 对照**
   ```dart
   // ❌ 旧 API → ✅ 新 API
   color.withOpacity(0.5) → color.withValues(alpha: 0.5)
   activeColor → activeTrackColor
   WillPopScope → PopScope
   ```

3. **响应式布局要求**
   - 必须使用 `LayoutBuilder` 监听窗口约束变化
   - 确保窗口 resize 时组件正确 rebuild

4. **禁止行为**
   - ❌ 忽略弃用警告（不使用 `// ignore: deprecated_member_use`）
   - ❌ 使用实验性 API（`@experimental` 标记）
   - ❌ 硬编码版本号假设

**实战示例**:

```dart
// ✅ 正确的自适应 Switch 组件
class AdaptiveCupertinoSwitch extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= 900;
    
    if (isDesktop) {
      return Transform.scale(
        scale: 0.85,
        child: CupertinoSwitch(
          value: value,
          onChanged: onChanged,
          activeTrackColor: activeTrackColor,  // 使用新 API
        ),
      );
    }
    
    return CupertinoSwitch(
      value: value,
      onChanged: onChanged,
      activeTrackColor: activeTrackColor,
    );
  }
}
```

---

### 规则 2: 组件特效设计规范

**文件**: `.qoder/rules/component-effects-design.md`

**触发条件**: 涉及 download_app UI 开发时自动加载

**核心原则**: 克制、流畅、有意义

**必备特效清单**:

| 类型 | 必需特效 | 实现方式 |
|------|---------|---------|
| 按钮点击 | 视觉反馈 | SpringScale / AnimatedOpacity |
| 桌面悬停 | 高亮效果 | HoverEffect |
| 页面切换 | 过渡动画 | FadeSlideIn |
| 列表增删 | 插入/删除动画 | AnimatedList |
| 加载状态 | 明确指示 | ShimmerEffect / ActivityIndicator |

**推荐缓动曲线**:

```dart
// 按钮点击
duration: Duration(milliseconds: 150-200),
curve: Curves.easeInOut

// 页面切换
duration: Duration(milliseconds: 300-400),
curve: Curves.ease

// 弹簧效果
duration: Duration(milliseconds: 400-500),
curve: Curves.elasticOut
```

**项目现有特效组件库** (`lib/components/`):

- `SpringScale`: 弹簧缩放点击效果
- `BounceIn`: 弹跳入场动画
- `FadeSlideIn`: 淡入 + 滑动
- `HoverEffect`: 悬停高亮
- `ShimmerEffect`: 骨架屏闪烁

**实战示例**:

```dart
// ✅ 浮动操作按钮：弹跳入场 + 弹簧点击
Positioned(
  right: 24,
  bottom: 24,
  child: SpringScale(
    onTap: _showAddTaskSheet,
    scale: 0.9,
    child: BounceIn(
      delayMs: 500,
      child: CupertinoButton.filled(
        onPressed: null,
        child: Icon(CupertinoIcons.add, size: 24),
      ),
    ),
  ),
)

// ✅ 设置页区块：依次淡入
ListView(
  children: [
    FadeSlideIn(delayMs: 0, offset: 12, child: _buildSection1()),
    FadeSlideIn(delayMs: 80, offset: 12, child: _buildSection2()),
    FadeSlideIn(delayMs: 160, offset: 12, child: _buildSection3()),
  ],
)
```

**禁止的特效**:

- ❌ 无限循环动画（除加载指示器）
- ❌ 超过 1 秒的过渡
- ❌ 随机延迟
- ❌ 违背物理规律的动画
- ❌ 干扰主要内容的炫技

---

## 📊 规则对比

| 维度 | 版本兼容性 | 特效设计 |
|------|-----------|---------|
| **关注点** | API 稳定性、弃用风险 | 用户体验、视觉反馈 |
| **检查时机** | 引入新 API 时 | 创建交互组件时 |
| **验证工具** | `flutter analyze` | 肉眼观察 + DevTools |
| **修复优先级** | 🔴 高（编译警告） | 🟡 中（体验优化） |
| **影响范围** | 全局代码质量 | 用户感知体验 |

---

## 🎯 应用场景

### 场景 1: 新增自定义组件

**步骤**:

1. **查版本** (规则 1)
   ```bash
   flutter --version
   cat pubspec.yaml | grep "sdk:"
   ```

2. **选 API** (规则 1)
   - 避免使用 deprecated API
   - 优先稳定方案

3. **加特效** (规则 2)
   - 添加点击反馈
   - 添加悬停效果（桌面端）
   - 添加过渡动画

4. **测性能** (规则 2)
   ```bash
   flutter run --profile
   # 观察 FPS，保持 60fps
   ```

**示例**:

```dart
/// 自适应卡片组件
class AdaptiveCard extends StatelessWidget {
  const AdaptiveCard({required this.child});
  
  final Widget child;
  
  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= 900;
    
    return HoverEffect(  // ✅ 特效：悬停高亮
      hoverChild: Container(
        decoration: BoxDecoration(
          color: CupertinoColors.systemGrey6.withValues(alpha: 0.3),  // ✅ 版本：使用 withValues
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      child: AnimatedContainer(  // ✅ 特效：平滑过渡
        duration: Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        padding: EdgeInsets.all(isDesktop ? 12 : 16),
        child: child,
      ),
    );
  }
}
```

---

### 场景 2: 修复弃用警告

**问题**: 编译时出现 `'withOpacity' is deprecated` 警告

**解决流程** (规则 1):

1. **定位所有使用位置**
   ```bash
   grep -r "withOpacity" lib/
   ```

2. **批量替换**
   ```dart
   // ❌ 旧写法
   Colors.blue.withOpacity(0.15)
   
   // ✅ 新写法
   Colors.blue.withValues(alpha: 0.15)
   ```

3. **验证修复**
   ```bash
   flutter analyze
   # 确认无 deprecated 警告
   ```

4. **回归测试**
   ```bash
   flutter run -d macos
   # 测试所有相关页面
   ```

**结果**: 修复 11 处，消除所有警告。

---

### 场景 3: 优化列表项交互

**需求**: 任务列表项需要更好的交互反馈

**实现** (规则 2):

```dart
// ✅ 优化前：无反馈
ListTile(
  title: Text(task.name),
  onTap: () => _selectTask(task),
)

// ✅ 优化后：多重反馈
HoverEffect(  // 桌面端悬停高亮
  hoverChild: Container(
    decoration: BoxDecoration(
      color: CupertinoColors.systemGrey6.withValues(alpha: 0.3),
      borderRadius: BorderRadius.circular(8),
    ),
  ),
  child: GestureDetector(
    onTap: () {
      HapticFeedback.lightImpact();  // 移动端触觉反馈
      _selectTask(task);
    },
    child: SpringScale(  // 点击弹簧反馈
      scale: 0.98,
      onTap: () => _selectTask(task),
      child: ListTile(
        title: Text(task.name),
      ),
    ),
  ),
)
```

**特效组合**:
1. `HoverEffect`: 桌面端鼠标悬停高亮
2. `SpringScale`: 点击时缩放反馈
3. `HapticFeedback`: 移动端触觉震动

---

## 🔗 相关资源

### 规则文件

- [component-version-compatibility.md](file:///Users/wanglianjiang/Documents/code/self/download/.qoder/rules/component-version-compatibility.md)
- [component-effects-design.md](file:///Users/wanglianjiang/Documents/code/self/download/.qoder/rules/component-effects-design.md)

### 项目组件

- `lib/components/animations.dart` - 动画组件库
- `lib/components/hover_effect.dart` - 悬停效果组件
- `lib/utils/responsive_layout.dart` - 响应式布局工具

### 外部文档

- [Flutter API Reference](https://api.flutter.dev/)
- [Flutter Animation 文档](https://docs.flutter.dev/ui/animations)
- [Material Motion 规范](https://m3.material.io/design/motion/)
- [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/)

---

## 📝 记忆更新

已创建两条项目记忆:

### 记忆 1: download_app 组件版本兼容性规范

**关键词**: Flutter版本, API兼容性, 弃用警告, withValues, LayoutBuilder, 响应式

**触发场景**:
- 新增 UI 组件时
- 遇到 deprecated 警告时
- Flutter 版本升级后
- 选择 API 方案时

### 记忆 2: download_app 组件特效设计规范

**关键词**: UI特效, 动画设计, SpringScale, FadeSlideIn, HoverEffect, 交互反馈

**触发场景**:
- 新增 UI 组件时
- 设计交互反馈时
- 优化用户体验时
- 创建自定义动画时

---

## ✅ 验证清单

### 规则文件

- [x] 创建 `component-version-compatibility.md`
- [x] 创建 `component-effects-design.md`
- [x] 文件格式符合规范（YAML frontmatter + Markdown 内容）
- [x] 触发条件设置为 `model_decision`
- [x] 描述清晰明确

### 内容质量

- [x] 包含核心原则和设计理念
- [x] 提供具体代码示例
- [x] 列出禁止行为和反例
- [x] 包含实战案例
- [x] 提供检查清单
- [x] 引用相关资源

### 记忆更新

- [x] 创建版本兼容性记忆
- [x] 创建特效设计规范记忆
- [x] 关键词准确全面
- [x] 使用场景明确

---

## 🚀 后续行动

### 立即执行

1. **审查现有代码**
   ```bash
   # 检查所有 deprecated 警告
   flutter analyze --no-fatal-infos
   
   # 查找未使用特效的交互组件
   grep -r "onTap\|onPressed" lib/ | grep -v "SpringScale\|HoverEffect"
   ```

2. **修复发现的问题**
   - 替换所有 `withOpacity` 为 `withValues`
   - 为关键交互组件添加特效

3. **团队同步**
   - 分享新规则文档
   - Code Review 时应用新规范

### 长期维护

- **每季度**: 运行 `flutter analyze` 检查新弃用 API
- **每次新增组件**: 对照特效检查清单
- **Flutter 升级后**: 阅读迁移指南，更新规则文档

---

## 📊 预期收益

### 代码质量提升

- ✅ 消除所有 deprecated 警告
- ✅ 提高 API 使用规范性
- ✅ 减少版本升级时的迁移成本

### 用户体验提升

- ✅ 所有交互组件有明确反馈
- ✅ 动画流畅自然，不卡顿
- ✅ 桌面端和移动端体验优化

### 开发效率提升

- ✅ 规则明确，减少决策时间
- ✅ 组件复用，避免重复造轮子
- ✅ Code Review 有据可依

---

## 💡 总结

本次规则更新为 download_app 项目建立了两项核心开发规范:

1. **版本兼容性**: 确保代码长期稳定，降低技术债务
2. **特效设计**: 提升用户体验，打造精致的交互细节

**核心理念**: 
- 稳定的代码比最新的 API 更重要
- 好的特效是"感觉不到存在，但缺失时会觉得不对劲"

这两条规则将作为项目开发的基石，指导未来的 UI 开发工作。
