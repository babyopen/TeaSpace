# PRD to Screen Mapping｜从需求到页面

## 1. 转换链路

`用户目标 → 用户故事 → 业务能力 → 用户流程 → 页面 → 组件 → 状态 → 数据/API → 验收`

不得从一段自然语言直接跳到大批量页面代码，中间需要可追踪的规格。

## 2. 用户故事格式

`作为 [用户类型]，我希望 [完成某任务]，以便 [获得价值]。`

每个故事附：
- ID：`US-001`
- 优先级：P0 / P1 / P2 / P3
- 前置条件
- 主成功路径
- 替代路径
- 异常路径
- 验收条件

## 3. 页面识别方法
从用户故事和流程中提取：
- 页面（Screen）
- 页面内区域（Section）
- 可复用组件（Component）
- 导航动作（Navigation）
- 系统级界面（Permission、Share Sheet、Picker 等）
- 后台能力（Background Task、Notification 等）

不要把每个弹窗都设计成独立页面，也不要遗漏系统界面与权限状态。

## 4. 页面清单字段

| 字段 | 说明 |
|---|---|
| Screen ID | 唯一编号，如 `SCR-001` |
| 页面名称 | 业务名称 |
| 入口 | 从哪里进入 |
| 目标 | 页面解决什么问题 |
| 核心内容 | 信息层级与主要区域 |
| 主操作 | 最重要的用户动作 |
| 次操作 | 次要动作 |
| 状态 | Loading / Empty / Error / Offline 等 |
| 数据 | 展示与提交的数据 |
| 导航 | Push / Tab / Sheet / Back 等 |
| 权限 | 是否依赖系统权限 |
| 验收 | 可观察、可验证条件 |

## 5. 状态矩阵
每个页面至少评估：
- Initial
- Loading
- Content
- Empty
- Error
- Offline
- Refreshing
- Permission denied
- Partial data
- Submitting / Success / Failure

并非每个页面都需要全部状态，但必须逐项判断并记录“不适用”的理由。

## 6. 输出顺序
1. 页面地图（Screen Map）
2. 用户流程（User Flow）
3. 页面清单（Screen Inventory）
4. 页面规格（Screen Spec）
5. 状态矩阵（State Matrix）
6. 数据/API 映射
7. 验收标准（Acceptance Criteria）

## 7. 防遗漏检查
- 每条 P0 用户故事是否至少映射到一个页面或后台能力？
- 每个页面是否有明确入口和退出路径？
- 页面主操作是否有成功与失败反馈？
- 是否定义权限拒绝、离线和空数据行为？
- 是否存在重复页面或重复组件？
