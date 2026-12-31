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

## 6. Tea Space（iOS SwiftUI）项目组件使用规范

> 本节仅约束**新代码与本次改动**；存量超大文件或历史写法不要求顺手全量重写。

### 6.1 页面层级与弹窗规范
- **二级页面统一使用底部 sheet**（`presentationDetents` + `glassSheetStyle()`），右上角放「完成」按钮（`.confirmationAction`）。
- **三级页面在当前 sheet 的 `NavigationStack` 内推入（push）**，不要在 sheet 上再弹出第二层 sheet。
- 弹出 Sheet 选型：
  - 新建/编辑表单：`GlassEditorSheet`
  - 版本/操作历史列表：`HistoryRecordSheet`
  - 批量移动分类：`BatchMoveCategorySheet`
  - 标签打印预览：`LabelPrintSheet`（数据载荷使用 `LabelPrintPayload`）
  - 设置与二级表单弹窗：`NavigationStack` + `insetGroupedSheetList()` + `glassSheetStyle()`（有 `InsetSheetContainer` 时优先复用）。

### 6.2 列表、行背景与分隔
- Sheet 内列表统一用 `insetGroupedSheetList()` + `insetGroupedRow()`（或项目现有统一行修饰器），不要再混用裸 `listRowBackground(...)`。
- 主页面有自定义背景时用 `customBackgroundIfNeeded(hasCustomBg)` + `adaptiveRowBackground(hasCustomBg)`。
- 卡片内细分隔线优先用 `SoftCardDivider` 或 `insetCardSeparators()`，避免混用裸 `Divider()`。

### 6.3 搜索、筛选与批量操作
- 主 Tab 页搜索与多选栏统一用 `searchableBatchToolbar`。
- 横向筛选胶囊用 `FilterBarView`，规格/杯型切换用 `PillSelectorView`。
- 底部批量操作栏统一用 `batchBottomToolbar` + `BatchActionItem` + `BatchCheckCircle`。

### 6.4 颜色、圆角与徽章
- 禁止在新代码或本次改动里直接写 `Color(red:...)`：语义色走 `AppTheme`，自定义 Hex 走 `Color(hex:scheme:)`（固定色传 `scheme: .light`）。
- 圆角优先使用 `AppRadius`（`sm=8`、`md=10`、`lg=12`、`card=14`、`sheet=22`）。
- 状态徽章优先使用 `StatusBadge`。

### 6.5 分层与文件体积边界（仅约束新代码和本次改动）
- `Views/` 不直接调用 `URLSession`、`FileManager`、`UserDefaults`、`JSONEncoder` / `JSONDecoder`，应下沉到 `Services/` 或 `Store`。
- 新增或本次拆分的单个 View 文件建议控制在 800 行以内，按「主视图 / 编辑器 / 历史弹窗」拆分。
- **允许例外**：热敏标签预览（`LabelPrintSheet`）、AI 对话气泡/卡片（`AIAssistantView`）、差异较大的复杂表单允许单独实现，不强行塞进通用外壳。
