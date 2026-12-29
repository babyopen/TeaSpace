# 架构决策记录（ADR）

## ADR-001：双轨端定位策略

- **背景**：当前仓库同时包含 `ios-swiftui/`（17,135 行）、零构建 Web 端 `js/`（15,272 行，兼 Capacitor 7 Android/低版本 iOS 打包源）以及旧参考骨架 `android/ShopModels.kt`。
- **决策**：维持 `ios-swiftui/` 为主力原生端，`js/` 保持零构建并继续作为 Web 与 Capacitor Android 源，直到明确审批启动 Kotlin + Jetpack Compose + Material 3 迁移。
- **替代方案**：立即全面重写 Android Compose 端。
- **代价**：短期内需维护 `Models.swift` 与 `js/data.js` 字段契约同步，并在文档中明确 `android/ShopModels.kt` 的参考/冻结定位。

## ADR-002：iOS Liquid Glass 统一封装与无障碍降级

- **背景**：直接使用 `.glassEffect(...)` 散落在业务视图中易造成内容层滥用玻璃、低版本编译不兼容及辅助功能可读性退化。
- **决策**：所有液态玻璃样式统一收敛至 `ios-swiftui/Theme.swift`（`GlassControlGroup`、`GlassControlModifier`），使用 `#if compiler(>=6.2)` + `@available(iOS 26.0, *)` 守卫，并在 `accessibilityReduceTransparency` 或 `colorSchemeContrast == .increased` 时退回纯色表面；内容层按钮统一使用 `.softActionPill(...)`。
- **替代方案**：每个视图单独判断系统版本与辅助功能。
- **代价**：新增通用修饰器维护点，但显著降低视觉漂移和编译风险。

## ADR-003：采用 `app-spec/` 作为 V4.0 唯一项目事实源

- **背景**：项目原有 `PROJECT_RULES.md` 与 `DESIGN_GUIDELINES.md`，但缺少 `REQ -> US -> FLOW -> SCR -> COMPONENT -> TASK -> TEST -> RESULT` 的结构化索引。
- **决策**：新增 `app-spec/`（`manifest.yaml`、`requirements.md`、`tasks.md`、`architecture/decisions.md`），并直接引用现有规则文档，不重复搬运内容。
- **替代方案**：仅在对话中维护临时计划。
- **代价**：每次迭代需同步更新 `manifest.yaml` 与 `tasks.md` 状态，但可实现完整追踪与审计。

## ADR-004：Android 端路线决策（TASK-007）

- **背景**：当前仓库 Android 实际出包路径为 `js/` + Capacitor 7（`npm run build:android:debug`），`android/ShopModels.kt` 为参考模型骨架，无独立 Compose Gradle 工程。
- **决策**：现阶段继续以 **Capacitor 7 + Web** 作为 Android 正式打包路径；`android/ShopModels.kt` 保持与 `ios-swiftui/Models.swift` 和 `js/data.js` 字段 1:1 同步（已于 `TASK-003` 补齐缺失字段），暂不启动全量 Compose 重写。
- **触发重新评估条件**：仅当 WebView 性能、离线原生能力或 Material 3 交互体验成为明确瓶颈时，按独立垂直切片启动 Kotlin + Jetpack Compose 迁移。
- **代价**：需持续维护 Web 端与 iOS 端业务逻辑一致性，但可避免双倍开发成本与行为漂移。
