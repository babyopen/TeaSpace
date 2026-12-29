# TeaSpace 开发任务与验收计划（V4.0）

| 任务 ID | 范围 | 依赖 | 状态 | 风险 | Definition of Done（DoD） |
|---|---|---|---|---|---|
| `TASK-001` | 建立 V4.0 事实源 `app-spec/` | 无 | completed | 低 | `manifest.yaml`、`requirements.md`、`tasks.md`、`architecture/decisions.md` 均已创建并与代码路径一致 |
| `TASK-002` | Xcode 模拟器验证当前 6 个未提交 SwiftUI 改动 | `TASK-001` | ready | 低 | `xcodebuild` 模拟器构建通过；核查亮/暗色与降低透明度表现；报告真实日志 |
| `TASK-003` | 跨端模型契约核对（`Models.swift` / `js/data.js` / `ShopModels.kt`） | `TASK-001` | completed | 中 | `Models.swift` 已确认含 `replyMode`/`customBgCleared`/`region`；已补齐 `ShopModels.kt` 缺失字段 |
| `TASK-004` | 扩展 `scripts/test-core.js` 覆盖 AI、跨端契约与云同步核心逻辑 | `TASK-003` | completed | 中 | 新增 7 项回归用例（含 >500 条分批、脏条目跳过与基线合并），共 22 passed, 0 failed |
| `TASK-005` | 新增 iOS 单元测试 Target（`TeaSpaceTests`） | `TASK-002` | in_review | 中 | 已配置 `project.yml` 与 `Tests/TeaSpaceCoreTests.swift`（`swiftc -parse` 通过，待 `xcodegen` + `xcodebuild test` 验证） |
| `TASK-006` | iOS 大文件垂直切片拆分（优先 `Store.swift`） | `TASK-005` | planned | 高 | 已输出 `app-spec/architecture/ios-refactor-plan.md`，待 `TASK-002` + `TASK-005` 跑通后逐片执行 |
| `TASK-007` | Android 路线决策与规范化 | `TASK-001` | completed | 中 | 已记录 `ADR-004`：维持 Capacitor 7 + Web 正式出包，`ShopModels.kt` 保持 1:1 契约同步 |

## 当前未提交改动保护清单（来自基线）

- `ios-swiftui/Theme.swift`
- `ios-swiftui/Views/AIAssistantView.swift`
- `ios-swiftui/Views/InventoryView.swift`
- `ios-swiftui/Views/PrepView.swift`
- `ios-swiftui/Views/ProfileCloudSheets.swift`
- `ios-swiftui/Views/RecipesView.swift`
