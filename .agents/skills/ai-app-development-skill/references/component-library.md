# 组件库规范

## 1. 组件规格
每个复用组件至少定义：
- 名称与用途
- 适用/不适用场景
- 结构与布局
- 尺寸与设计 token
- 变体（Primary / Secondary / Destructive 等）
- 状态（Default / Pressed / Focused / Disabled / Loading / Error）
- 交互与反馈
- 无障碍语义
- 平台实现与版本限制

## 2. 常见组件清单
### 导航
- Top App Bar / Navigation Bar / Tab Bar
- Bottom Navigation
- Navigation Drawer / Sidebar
- Breadcrumb（适用时）
### 输入
- Text Field / Text Area / Search Field
- Checkbox / Radio / Switch
- Slider / Date Picker / Picker
### 内容
- List / List Item
- Card / Tile
- Avatar / Badge / Chip
- Divider / Section Header
### 反馈
- Alert / Dialog
- Snackbar / Toast / Banner
- Progress Indicator
- Skeleton / Empty State / Error State
### 操作
- Button / Icon Button
- Menu / Context Menu
- FAB
- Sheet / Popover

## 3. 状态不可省略
至少检查：
- Default
- Pressed / Hovered（设备适用时）
- Focused
- Selected
- Disabled
- Loading
- Error
- Empty
- Success

## 4. 设计 token 建议
```text
color/
  background, surface, surfaceElevated, textPrimary, textSecondary,
  accent, success, warning, error, separator
spacing/
  xxs, xs, sm, md, lg, xl, xxl
radius/
  small, medium, large, pill
typography/
  display, title, headline, body, caption, label
motion/
  fast, normal, slow, easingStandard, easingEmphasized
```
具体数值根据平台规范、品牌和实际屏幕验证，不要照抄固定数值。

## 5. 复用原则
抽象应来自重复且稳定的需求。不要为了“组件化”把只使用一次、没有稳定边界的简单布局过度封装。
