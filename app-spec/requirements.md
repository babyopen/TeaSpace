# TeaSpace PRD 与需求规格（V4.0）

- 基线版本：`v3.26.1`（`package.json`: `3.26.1`，构建日期 `2026-12-30`）
- 关联约束：[`PROJECT_RULES.md`](../PROJECT_RULES.md)、[`DESIGN_GUIDELINES.md`](../DESIGN_GUIDELINES.md)
- 事实源索引：[`manifest.yaml`](./manifest.yaml)

## 产品目标

为茶饮门店提供离线可用、多端同步、安全可控的门店运营工作台，覆盖配方查询与维护、仓库库存与盘点、效期预警与标签打印、备料/SOP、AI 门店助手与数据备份。

## 核心需求清单

| 需求 ID | 优先级 | 标题 | 用户故事 | 页面/模块 | 状态 |
|---|---|---|---|---|---|
| `REQ-001` | P0 | 配方管理与多规格展示 | `US-001`, `US-002` | `SCR-001`, `SCR-002` | implemented |
| `REQ-002` | P0 | 仓库库存与盘点流程 | `US-003`, `US-004` | `SCR-003`, `SCR-004` | implemented |
| `REQ-003` | P0 | 效期预警与飞鹅标签打印 | `US-005` | `SCR-005` | implemented |
| `REQ-004` | P0 | 备料 / SOP 文档与分类一致性 | `US-006` | `SCR-006` | implemented |
| `REQ-005` | P0 | 多门店云同步、权限与数据安全 | `US-007` | `SCR-007`, `SCR-008`, `cloudfunctions/` | needs_verification |
| `REQ-006` | P0 | AI 门店助手与草稿入库 | `US-008`, `US-009` | `SCR-009` | implemented |
| `REQ-007` | P1 | 本地备份、WebDAV 与个性化设置 | `US-010` | `SCR-007`, `SCR-008` | implemented |
| `REQ-008` | P1 | iOS 原生 Liquid Glass 分层与无障碍降级 | `US-011` | `Theme.swift` + 全视图 | in_review |
| `REQ-009` | P2 | Android 平台规范对齐与路线决策 | `US-012` | `android/` / Capacitor | specified |

## 用户流程

- `FLOW-001` 配方与备料：`SCR-001` / `SCR-006` → 筛选/搜索/切换规格 → 查看或编辑 → 历史版本恢复（`SCR-002`）。
- `FLOW-002` 库存与盘点：`SCR-003` → 快捷增减或内联修改 → 进入盘点（`SCR-004`）→ 提交差异报告并记录历史。
- `FLOW-003` 效期与打印：`SCR-005` → 登记开封批次 → 预警角标更新 → 核销或唤起标签打印。
- `FLOW-004` AI 辅助录入：`SCR-009` → 提问或上传图片/PDF → 生成草稿卡片 → 重复检查/选择分类 → 确认入库。
- `FLOW-005` 云同步与备份：`SCR-007` → 登录/成员管理 → 增量同步或 `SCR-008` 分模块 WebDAV 备份恢复。

## 不可破坏约束

1. 底部主导航保持 4 个核心标签（配方 / 仓库 / 效期 / 我的），iOS 26+ 保留 AI 助手独立浮动入口。
2. 禁止静默清空本地数据或破坏旧版 JSON 备份兼容性；修改存储键必须保留旧键兜底。
3. 飞鹅云打印等写操作严格限定 `owner` 权限；凭据仅存安全存储。
4. Liquid Glass 仅用于浮动导航与控件层，必须支持降低透明度与增强对比度降级。
