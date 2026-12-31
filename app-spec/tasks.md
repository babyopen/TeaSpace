# TeaSpace 开发任务与验收计划（V4.0）

| 任务 ID | 范围 | 依赖 | 状态 | 风险 | Definition of Done（DoD） |
|---|---|---|---|---|---|
| `TASK-001` | 建立 V4.0 事实源 `app-spec/` | 无 | completed | 低 | `manifest.yaml`、`requirements.md`、`tasks.md`、`architecture/decisions.md` 均已创建并与代码路径一致 |
| `TASK-002` | Xcode 模拟器验证 Liquid Glass 合规 SwiftUI 改动 | `TASK-001` | completed | 低 | 用户本机 Xcode `Cmd+Shift+K` → `Cmd+B` 验证通过（2026-12-29） |
| `TASK-003` | 跨端模型契约核对（`Models.swift` / `js/data.js` / `ShopModels.kt`） | `TASK-001` | completed | 中 | `Models.swift` 已确认含 `replyMode`/`customBgCleared`/`region`；已补齐 `ShopModels.kt` 缺失字段 |
| `TASK-004` | 扩展 `scripts/test-core.js` 覆盖 AI、跨端契约与云同步核心逻辑 | `TASK-003` | completed | 中 | 新增 7 项回归用例（含 >500 条分批、脏条目跳过与基线合并），共 22 passed, 0 failed |
| `TASK-005` | 新增 iOS 单元测试 Target（`TeaSpaceTests`） | `TASK-002` | completed | 中 | 用户本机 Xcode `Cmd+U` 运行 `TeaSpaceTests` 全部通过（2026-12-29） |
| `TASK-006` | iOS 大文件垂直切片拆分（优先 `Store.swift`） | `TASK-005` | completed | 高 | 切片 1–6 全部拆出并注册工程（`CategoryService.swift`、`FeieyunPrinterService.swift`、`DataMergeService.swift`、`Store+Backup.swift`、`Store+Printer.swift`、`Store+BatchAndCategory.swift`）；`Store.swift` 从 2233 行降至 1219 行，用户本机 Xcode `Cmd+B` / `Cmd+U` 全部通过（2026-12-30） |
| `TASK-007` | Android 路线决策与规范化 | `TASK-001` | completed | 中 | 已记录 `ADR-004`：维持 Capacitor 7 + Web 正式出包，`ShopModels.kt` 保持 1:1 契约同步 |

## 当前未提交改动保护清单（来自基线）

- `AGENTS.md`
- `ios-swiftui/Components/FilterBarView.swift`
- `ios-swiftui/Components/HistoryRecordSheet.swift`
- `ios-swiftui/ContentView.swift`
- `ios-swiftui/Services/DataMergeService.swift`
- `ios-swiftui/Services/FeieyunPrinterService.swift`
- `ios-swiftui/Store.swift`
- `ios-swiftui/Store+Backup.swift`
- `ios-swiftui/Store+BatchAndCategory.swift`
- `ios-swiftui/Store+CloudSync.swift`
- `ios-swiftui/Store+Printer.swift`
- `ios-swiftui/TeaSpace.xcodeproj/project.pbxproj`
- `ios-swiftui/Theme.swift`
- `ios-swiftui/Views/AIAssistantView.swift`
- `ios-swiftui/Views/ExpiryView.swift`
- `ios-swiftui/Views/InventoryView.swift`
- `ios-swiftui/Views/PrepView.swift`
- `ios-swiftui/Views/ProfileCloudSheets.swift`
- `ios-swiftui/Views/ProfileSheets.swift`
- `ios-swiftui/Views/ProfileView.swift`
- `ios-swiftui/Views/RecipesView.swift`

## 3.26.7 门店/角色/数据隔离定版改造（2026-12-31，待部署）

- 状态：代码完成，待部署（云函数 + Web 静态站 + iOS 装机验证）；部署前须在 CloudBase 建 `audit_logs` 集合及 `brandId+createdAt`、`storeId+createdAt` 索引。
- 范围：成员按店组织、新增/改角色必带 storeId、已有账号加店/调店/移出本店、全局停用与按店停用分开、品牌/门店改名、门店软删除归档 30 天可恢复、停用门店不可进、审计日志、同步 STORE_MISMATCH 校验、登录记住上次门店、双标签防护、guest 数据提示导入；brandManage 品牌级权限不可覆盖授予。
- 方案 A 定版（用户确认有意改版）：无 Tab 顶部常驻当前门店条；切店入口在「我的」页，多门店时显示（Web 多店入口 / iOS 切换门店 Menu）；单店/访客不显示当前门店标识。
- REQ-005 仍为 needs_verification，待双设备真机验收后更新。

## REQ-010 双通道更新发布改造（2026-12-31，in_review）

- 范围：仅 `.github/workflows/*.yml`、`README.md`、`app-spec/**`；OTA manifest 生成脚本 `scripts/build-update-manifests.mjs` 与客户端判新逻辑由并行任务交付，workflow 已按约定参数调用并带内联兜底与发布前自检。
- 待验证：功能分支手动触发三条 workflow 均只产 artifact 不动 Release；main 发布后 Release 资产齐全（APK/www-update.zip/双 manifest/原生 IPA/ios-release.json/Legacy IPA）；客户端 OTA 判新下载与原生版更新提示真机各验一轮。
