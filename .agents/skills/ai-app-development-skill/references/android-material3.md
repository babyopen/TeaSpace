# Android Material 3 与 Jetpack Compose 指南

## 1. 技术基准

- 语言：Kotlin。
- UI：Jetpack Compose。
- 设计体系：Material Design 3。
- 可参考：Material 3 Expressive（按项目依赖和实际可用组件采用）。
- 架构：根据规模采用 ViewModel、Repository、分层架构等。

## 2. 常见组件术语

| 中文 | Material / Compose 术语 |
|---|---|
| 顶部应用栏 | TopAppBar |
| 中心对齐顶部栏 | CenterAlignedTopAppBar |
| 底部导航栏 | NavigationBar |
| 导航栏项目 | NavigationBarItem |
| 导航抽屉 | NavigationDrawer |
| 悬浮操作按钮 | FloatingActionButton |
| 扩展悬浮按钮 | ExtendedFloatingActionButton |
| 卡片 | Card |
| 列表项 | ListItem |
| 芯片 | AssistChip / FilterChip / InputChip |
| 分段按钮 | SegmentedButton |
| 底部面板 | ModalBottomSheet |
| 对话框 | AlertDialog |
| 菜单 | DropdownMenu |
| 文本输入 | TextField / OutlinedTextField |
| 开关 | Switch |
| 复选框 | Checkbox |
| 单选按钮 | RadioButton |
| 进度指示器 | CircularProgressIndicator / LinearProgressIndicator |
| Snackbar | Snackbar |
| 提示 | Tooltip |

具体组件名和 API 以项目所使用的 Material 3 依赖版本为准。

## 3. Android 页面结构术语

- Status Bar：状态栏。
- Top App Bar：顶部应用栏。
- Content Area：内容区域。
- Navigation Bar：底部导航。
- Navigation Drawer：侧边导航抽屉。
- System Bars：系统栏。
- WindowInsets：系统窗口边缘插入区域。
- Edge-to-Edge：内容延伸到屏幕边缘的布局方式。
- Predictive Back：预测性返回手势体验。

## 4. 设计与实现原则

1. 使用 Material 3 主题系统统一颜色、形状和排版。
2. 支持动态颜色（设备和产品条件允许时）。
3. 正确处理 Edge-to-Edge 和 WindowInsets。
4. 不让内容被状态栏、导航栏、键盘或系统手势区域遮挡。
5. 底部导航只承载顶层目的地，不用于所有次级操作。
6. 主要操作可以使用 FAB，但避免多个 FAB 争夺注意力。
7. 使用 Material 组件的默认交互语义，必要时再定制。
8. 点击反馈、焦点、键盘和返回行为要符合 Android 习惯。
9. 适配不同屏幕宽度、字体缩放和横竖屏。
10. 检查深色模式、对比度和无障碍语义。

## 5. Compose 工程建议

常见分层：
- `ui/`：页面和可复用 Composable。
- `ui/components/`：通用 UI 组件。
- `ui/theme/`：Color、Typography、Shape、Theme。
- `navigation/`：导航图和路由。
- `domain/`：业务模型和用例（项目需要时）。
- `data/`：Repository 和数据源。
- `network/`：网络访问。
- `storage/`：本地存储。
- `feature/`：按业务功能拆分模块（中大型项目）。

## 6. 状态与交互

- 使用单向数据流（Unidirectional Data Flow）作为常见设计方向。
- UI 通过状态渲染内容，通过事件向 ViewModel 或状态持有者发送操作。
- 明确区分 Loading、Success、Empty、Error。
- 对网络请求提供重试和取消策略。
- 避免把业务规则直接写进 Composable。
- 避免不必要的重组和昂贵计算。

## 7. 推荐提示词

“请使用 Kotlin 和 Jetpack Compose，按照 Material Design 3 设计 Android 页面。正确处理 Edge-to-Edge、WindowInsets、系统栏和预测性返回。使用统一主题、语义颜色、排版和形状。请实现真实交互、加载/空/错误状态、无障碍语义及不同屏幕尺寸适配。所有 API 必须与项目依赖版本兼容。”
