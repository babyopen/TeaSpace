# 导航与页面布局

## 1. 导航类型
- **层级导航（Hierarchical）**：从列表进入详情，再返回上级。
- **顶级导航（Top-level）**：切换 App 的主要功能区域。
- **分页/分段（Tabs / Segmented）**：同一上下文中的同级内容切换。
- **模态流程（Modal Flow）**：短时任务、创建、编辑或确认。
- **深链接（Deep Link）**：从外部直接进入指定内容。

## 2. 组件选择
| 场景 | iOS 常见选择 | Android 常见选择 |
|---|---|---|
| 顶级目的地 | Tab Bar / TabView | NavigationBar / Rail / Drawer |
| 层级页面 | 二级页面用底部 Sheet（「完成」在右上角），三级页面在 Sheet 的 `NavigationStack` 内推入，不弹第二层 Sheet | Navigation Compose / NavHost |
| iPad 多栏 | NavigationSplitView | Adaptive panes / list-detail |
| 临时任务 | Sheet（统一加 `.glassSheetStyle()`） | ModalBottomSheet / Dialog |
| 页面内切换 | Picker / Segmented control / Tabs | TabRow / Segmented-style control |

以上是常见映射，不代表两平台组件行为完全相同。

## 3. 页面区域术语
- Status Bar / System Bars：系统状态区域
- App Bar / Navigation Bar：应用导航和操作区域
- Content Area：主体内容区
- Bottom Navigation / Tab Bar：顶级导航区域
- Safe Area / Window Insets：安全区域和系统 inset
- Floating Action Button：强调主要创建动作的悬浮按钮

## 4. 响应式与自适应
布局应根据可用空间而不是单一设备型号决定。明确：
- Compact / Medium / Expanded 宽度
- 最小可用宽度与内容最大宽度
- 单栏、双栏、三栏切换条件
- 横竖屏与窗口变化行为
- 内容优先级与隐藏/折叠策略

## 5. 导航验收
- 每个页面有明确入口和返回路径。
- 当前选中目的地清晰。
- 深链接、返回栈和恢复状态符合预期。
- 导航控件不遮挡内容。
- 模态关闭、取消和保存行为明确。
