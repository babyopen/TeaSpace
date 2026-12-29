# Task Planning & Traceability｜任务拆分与追踪

## 1. 任务拆分原则
- 任务应可独立实施、独立验证。
- 优先按垂直切片拆分，不要先造完所有基础设施再开始用户功能。
- 每个任务限定清晰的文件或模块范围。
- 每个任务必须有完成定义（Definition of Done）。

## 2. 任务字段

| 字段 | 说明 |
|---|---|
| Task ID | `TASK-001` |
| Requirement | 对应 `REQ-*` / `US-*` |
| Platform | Shared / iOS / Android |
| Scope | 具体工作 |
| Dependencies | 前置任务 |
| Priority | P0-P3 |
| Risk | Low / Medium / High |
| Files | 预计修改范围 |
| Tests | 测试方式 |
| DoD | 完成定义 |

## 3. 推荐阶段
1. 工程基线与构建验证
2. Design Tokens 与基础组件
3. 导航与应用壳层
4. 核心数据模型与 API 契约
5. 核心用户流程垂直切片
6. 次要功能
7. 异常与边界场景
8. 无障碍、性能和安全
9. 回归测试与发布准备

## 4. 依赖与风险
- 先处理会阻塞多个任务的技术风险。
- 外部 API、登录、支付、推送和权限属于高风险依赖。
- 数据库迁移必须定义升级、失败恢复和兼容策略。
- 跨平台共享业务规则不等于共享 UI 结构。

## 5. 进度状态
`Not Started → Ready → In Progress → Blocked → In Review → Verified → Done`

“Done”必须有证据，例如测试结果、构建记录或验收截图。

## 6. 追踪矩阵
建立：
`REQ → US → FLOW → SCR / API → TASK → TEST → RESULT`

任何 P0 需求若没有测试或验收映射，视为未闭环。
