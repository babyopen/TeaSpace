# Android Material Design 3 / Jetpack Compose

## 1. 技术基线
- Kotlin + Jetpack Compose。
- Material 3 组件与主题；按项目依赖版本核对 API。
- 使用 Android 官方推荐的生命周期、状态和导航方案。
- 不把 iOS 控件外观直接搬到 Android。

## 2. 主题
集中定义：
- `ColorScheme`
- `Typography`
- `Shapes`
- `MaterialTheme`
- 设计 token：间距、尺寸、圆角、动画时长等

支持动态颜色时应提供稳定 fallback，并检查品牌色、对比度与深色主题。

## 3. 常见组件
- `Scaffold`：页面骨架与系统栏/导航区域协调。
- `TopAppBar`：顶部应用栏。
- `NavigationBar`：底部顶级导航。
- `NavigationRail`：中等宽度设备的侧边导航。
- `NavigationDrawer`：抽屉导航。
- `NavigationSuiteScaffold`：按窗口尺寸适配导航形态（版本适用性需核对）。
- `LazyColumn` / `LazyRow`：高效列表。
- `ModalBottomSheet`、`AlertDialog`、`Snackbar`：反馈和操作层。

## 4. 自适应布局
- 根据窗口宽度和姿态选择 NavigationBar、Rail、Drawer 或多栏布局。
- 使用 Window Size Class 或项目采用的等效策略。
- 处理横屏、折叠屏、平板、分屏和窗口缩放。
- 不要只按设备型号判断布局。

## 5. Compose 状态
- 使用 `remember` / `rememberSaveable` 管理适当的 UI 状态。
- 使用 ViewModel 暴露可观察 UI State。
- 使用单向数据流：State 向下、Event 向上。
- 副作用放入适当的 effect 或 ViewModel，不在 Composable 每次重组时重复执行。

## 6. 检查清单
- [ ] Back 行为正确
- [ ] 系统栏 inset 处理正确
- [ ] 触控目标与语义标签合理
- [ ] 深色模式与动态颜色可读
- [ ] 字体缩放和 RTL 方向可用
- [ ] 大屏与折叠屏布局适配
- [ ] 列表使用稳定 key，避免不必要重组
