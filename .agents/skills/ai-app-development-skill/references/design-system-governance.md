# Design System Governance｜设计系统治理

## 1. 目标

让设计规范不仅是颜色和圆角清单，而是能被设计、开发、测试共同引用的契约。

## 2. Token 分层

### Foundation Tokens
- Color：品牌色、语义色、背景、表面、文字、边框、状态色
- Typography：字体家族、字号、字重、行高、字间距
- Spacing：统一间距刻度
- Radius：圆角等级
- Elevation：阴影、层级或材质深度
- Motion：时长、缓动、位移和弹簧参数
- Icon：尺寸、描边、填充和对齐规则
- Breakpoints：窗口尺寸类别与布局断点

### Semantic Tokens
不要在业务页面直接引用无语义的颜色值。应使用 `text.primary`、`surface.secondary`、`status.error` 等语义名称。

### Component Tokens
组件级变量，如按钮高度、内边距、图标间距、边框和禁用态。

## 3. Token 命名

建议采用：
`{category}.{role}.{variant}.{state}`

示例：
- `color.text.primary`
- `color.surface.elevated`
- `button.primary.background.pressed`
- `navigation.tab.icon.selected`
- `motion.sheet.present.duration`

避免：
- `blue2`、`gray7` 这种无法表达用途的名称
- 同一语义在不同页面重复定义
- 组件私自覆盖全局 Token

## 4. 主题与模式
至少考虑：
- Light / Dark
- 高对比度需求
- 系统强调色或品牌主题
- 动态字体
- 平台原生外观差异

## 5. 组件契约

每个共享组件必须定义：
- 用途与不适用场景
- API / Props
- 状态：default、pressed、selected、disabled、loading、error
- 尺寸与布局约束
- 无障碍标签与语义
- 交互反馈
- 平台差异
- 测试案例

## 6. 变更治理
- Token 变更需说明影响范围。
- 破坏性 API 变更应提供迁移说明。
- 新组件先判断是否能组合现有组件。
- 组件不得因单一页面特例而污染通用 API。
- 视觉更新需同步截图基准和验收规则。

## 7. 交付要求
输出 Token 表、组件目录、组件契约、主题策略、版本策略和迁移说明。
