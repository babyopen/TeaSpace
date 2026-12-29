# Manifest 字段说明

## 目的
Manifest 是项目规格索引，不是运行时配置，也不是要求所有项目引入 YAML 解析器。

## 核心对象
- `project`：项目名称、版本、平台和规格目录。
- `requirements`：需求 ID、优先级、状态、用户故事和验收条件。
- `user_stories`：用户故事及其需求关联。
- `flows`：用户流程和页面顺序。
- `screens`：页面规格文件、支持平台、组件和状态。
- `components`：组件契约位置。
- `tasks`：实施任务、依赖、平台和状态。
- `tests`：测试类型、关联需求和结果。

## 状态建议
需求：`draft / specified / approved / implemented / verified`
任务：`backlog / ready / in_progress / blocked / review / verified / done`
测试：`planned / passed / failed / not_run / blocked`

## 规则
- ID 稳定且唯一，不因标题变化而随意重编号。
- 需求删除应保留变更记录或标记 deprecated。
- `done` 必须有验证证据。
- 不允许将 `not_run` 当作 `passed`。
- 同一页面可以同时被多个用户流程引用。
- Shared 只表示业务/数据共享，不意味着 UI 必须跨平台共用。
