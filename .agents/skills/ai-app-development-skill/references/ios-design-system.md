# iOS / iPadOS 原生设计系统

## 1. 技术基线
- 原生优先：Swift + SwiftUI；需要时与 UIKit 互操作。
- 先检查 Xcode、Swift、SDK 和 Deployment Target。
- API 是否可用以实际 SDK、系统版本和官方文档为准。
- 不要凭空创建系统 API 名称；不确定时先验证。

## 2. 常见页面结构
- `NavigationStack`：层级导航。
- `TabView`：顶级目的地切换或分页场景，按实际用途配置。
- `NavigationSplitView`：适合 iPad 与大屏的分栏导航。
- `ScrollView` / `List`：滚动内容与结构化列表。
- `safeAreaInset`：在安全区域边缘插入内容。
- `sheet` / `popover` / `alert` / `confirmationDialog`：按任务重要性选择呈现方式。

## 3. 视觉规范
- 优先使用语义色（例如 primary、secondary、tint、背景语义色），支持深浅色。
- 使用系统字体与 Dynamic Type；避免把所有文字固定为像素尺寸。
- 使用 SF Symbols 时选择语义正确的符号，并提供 VoiceOver 标签。
- 统一 spacing、radius、typography、color、elevation/material tokens。
- 内容优先，避免装饰性玻璃、渐变和阴影互相竞争。

## 4. 组件命名与复用约定
- 以项目现有 `Components/` 与 `Theme.swift` 命名为准：`FilterBarView`、`ToolbarSearchField`、`searchableBatchToolbar`、`BatchCheckCircle`、`batchBottomToolbar`、`BatchMoveCategorySheet`、`GlassEditorSheet`、`HistoryRecordSheet`、`LabelPrintSheet`、`PillSelectorView`、`StatusBadge`、`AppRadius`。
- 空状态优先复用系统原生 `ContentUnavailableView`，不再重复包一层 `EmptyStateView`。
- 已清理零引用的 `ContentCardModifier` / `contentCard`，新代码不要重新引入同名空壳组件。
- 命名按项目现有约定调整，不要为了统一而破坏已有 API。

## 5. iPad 适配
- 使用可用宽度、size class 和布局容器进行适配。
- 大屏优先考虑分栏、侧边栏、内容最大宽度与合理留白。
- 支持横竖屏、键盘、指针和多任务尺寸变化。
- 如果用户要求严格保留现有 iPad UI，必须保持原有结构和视觉，不主动重新设计。

## 6. 检查清单
- [ ] Safe Area 正确
- [ ] 深色模式可读
- [ ] Dynamic Type 不截断关键内容
- [ ] VoiceOver 标签和顺序合理
- [ ] 导航返回行为符合系统惯例
- [ ] iPhone / iPad 尺寸适配
- [ ] 键盘、焦点和外接设备操作正常
