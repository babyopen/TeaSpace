---
name: ai-app-development-design
description: 用于规划、设计、实现和审查 Android 与 iOS 原生 App。包含 UI/UX 专业术语、平台设计规范、iOS Liquid Glass、Android Material 3、页面组件、交互状态、架构要求和可复用 AI 编程提示词。当用户要求开发 App、设计移动端界面、编写 SwiftUI 或 Jetpack Compose、制定 UI 规范或优化现有 App 时使用。
---

# AI App 开发与设计 Skill

## 目标

将自然语言产品需求转化为可实施的原生 App 方案，并在开发过程中保持平台一致性、界面质量、可维护性和功能完整性。

## 工作原则

1. **先理解需求，再设计，再编码。** 需求复杂或涉及现有项目时，先检查项目结构、依赖、现有页面和业务逻辑。
2. **平台原生优先。** iOS 使用 Swift + SwiftUI；Android 使用 Kotlin + Jetpack Compose。除非用户明确要求，不用 WebView 模拟原生界面。
3. **平台体验分别设计。** 不要把 iOS 界面直接复制到 Android，或把 Android 交互直接复制到 iOS。
4. **功能真实可用。** 不用静态 UI、假按钮或硬编码演示数据冒充已完成的业务功能。
5. **组件化但不过度抽象。** 抽取重复、稳定且有明确职责的组件。
6. **UI 与业务逻辑分离。** 页面负责展示和交互，业务逻辑、数据访问、网络请求和持久化应有清晰边界。
7. **无障碍和适配不可忽略。** 考虑动态字体、对比度、触控尺寸、系统安全区域、深色模式、屏幕尺寸和横竖屏。
8. **不虚构 API。** 使用当前项目 SDK 中确实存在的 API；不确定时先核实 SDK 版本和官方文档。
9. **保留用户现有功能。** 修改现有项目前先理解现有逻辑，未经授权不删除或重构用户未要求变更的功能。
10. **逐步验收。** 每个阶段都应构建、运行或测试，明确报告已完成、未完成和风险。

## 平台设计基准

### iOS
- 技术：Swift、SwiftUI。
- 设计基准：Apple Human Interface Guidelines。
- 视觉方向：采用当前 SDK 支持的 Apple Liquid Glass 设计语言。
- 优先使用系统导航、材质、SF Symbols、语义颜色和系统交互。
- Liquid Glass 主要用于导航和交互控件；内容区域优先保证阅读性，不要把所有卡片都做成透明玻璃。
- 根据 SDK 版本决定是否可用 `.glassEffect`、`Glass`、`GlassEffectContainer` 等 API；先确认可用性和部署目标。
- 适配 Safe Area、状态栏、Home Indicator、Dynamic Type、Reduce Transparency、Increase Contrast、Light/Dark Mode。

### Android
- 技术：Kotlin、Jetpack Compose。
- 设计基准：Material Design 3，必要时参考 Material 3 Expressive。
- 正确处理 Edge-to-Edge、WindowInsets、系统栏、手势导航和预测性返回。
- 使用 Material 组件、语义颜色、动态颜色（适用时）和一致的形状/间距体系。
- 避免将 iOS 的悬浮 Tab Bar 机械照搬为 Android 底部导航。

## 标准工作流程

### 阶段 1：需求分析
输出：
- 产品目标与目标用户
- 核心功能与非目标
- 用户使用流程
- 页面清单
- 数据实体和数据来源
- 权限、网络、离线和隐私需求
- 验收标准与未决问题

### 阶段 2：信息架构与导航
输出：
- 页面层级
- 全局导航结构
- 页面内导航
- 页面跳转图
- 深层链接需求
- 返回行为和状态恢复策略

### 阶段 3：设计系统
定义：
- Color Tokens
- Typography Tokens
- Spacing Tokens
- Radius / Shape Tokens
- Elevation / Shadow Tokens
- Motion Tokens
- Iconography
- 组件状态和无障碍规则

### 阶段 4：组件与页面设计
先建立通用组件，再实现具体页面。每个组件说明：
- 用途
- 属性和状态
- 交互行为
- 加载/空/错误/禁用状态
- 平台差异
- 无障碍标签

### 阶段 5：工程实现
建议分层：
- Presentation / UI
- Domain / Business Logic
- Data
- Networking
- Persistence / Storage
- Shared Design System

不要为了套用某种架构而增加无必要的复杂度。根据项目规模选择 MVVM、分层架构或其他合理结构。

### 阶段 6：验证
至少检查：
- 编译与运行
- 页面导航
- 所有按钮和操作
- 加载、空数据、错误和重试状态
- 网络失败与离线行为
- 权限拒绝和权限撤销
- 深浅色模式
- 屏幕尺寸与安全区域
- 动态字体和无障碍
- 性能、内存和日志
- 回归测试

## 默认输出结构

用户没有指定格式时，按以下顺序组织：
1. 需求理解与假设
2. 页面和功能清单
3. 导航与交互流程
4. Android / iOS 平台设计方案
5. 设计系统和组件清单
6. 技术架构与目录结构
7. 分阶段实施计划
8. 风险和待确认事项
9. 验收标准

## 参考资料

根据任务读取相关文件：
- `references/ui-ux-glossary.md`：页面区域、组件和交互术语。
- `references/ios-liquid-glass.md`：iOS Liquid Glass 设计与 SwiftUI 实施提示。
- `references/android-material3.md`：Android Material 3 与 Compose 术语和规则。
- `references/architecture-and-quality.md`：工程架构、质量与验收。
- `references/prompt-templates.md`：可直接复用的 AI 提示词。

## 使用提示词时的约束

- 提示词是需求表达模板，不替代实际项目分析。
- 先核对用户目标平台、最低系统版本、现有代码和依赖。
- 不承诺未验证的编译结果。
- 不把“最新版本”写成固定 API 保证；以用户当前安装的 SDK 和官方文档为准。
