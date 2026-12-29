# iOS 大文件垂直切片拆分计划（TASK-006）

> 前置条件：`TASK-002`（Xcode 模拟器构建）与 `TASK-005`（`TeaSpaceTests` 在模拟器跑通）均已通过后，按单切片逐个执行，禁止一次性重写。

## 拆分优先级

| 顺序 | 目标文件（当前行数） | 拆出模块 | 风险 | 验收要求 |
|---|---|---|---|---|
| 1 | `ios-swiftui/Store.swift`（2,124） | `Services/CategoryService.swift`（分类合并/重命名/删除纯函数） | 低 | 搬移后补齐 `TeaSpaceTests` 分类合并单测，行为 100% 等价 |
| 2 | `ios-swiftui/Store.swift`（2,124） | `Services/BackupCodec.swift`（JSON 导入导出与旧版兼容编解码） | 中 | 旧版备份与分模块导入行为等价 |
| 3 | `ios-swiftui/Views/RecipesView.swift`（1,747） | `Views/Recipes/RecipeEditorSheet.swift`、`RecipeHistorySheet.swift` | 低 | 仅拆分视图子文件，不改业务逻辑与交互 |
| 4 | `ios-swiftui/Views/InventoryView.swift`（1,340） | `Views/Inventory/StocktakeView.swift`、`StocktakeLogsSheet.swift` | 低 | 盘点草稿隔离与差异计算不变 |
| 5 | `ios-swiftui/Views/PrepView.swift`（1,139） | `Views/Prep/PrepEditorSheet.swift` | 低 | 编辑与历史版本恢复不变 |
| 6 | `ios-swiftui/Views/AIAssistantView.swift`（1,072） | `Views/AI/AIChatCardView.swift`、`AISettingsSheet.swift` | 低 | 保留 `GlassControlGroup` 与 `.softActionPill` 分层 |

## 安全护栏

- 每拆完 1 个切片，立即执行 `xcodebuild build` + `xcodebuild test` 并核对 `git diff`。
- 严禁在拆分过程中顺手变更数据结构、`STORAGE_KEY` 或 Liquid Glass 交互表现。
