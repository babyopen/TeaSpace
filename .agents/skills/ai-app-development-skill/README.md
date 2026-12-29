# AI App Development Skill V4.0

V4.0 是面向 ChatGPT + Codex 的 App 全流程开发体系。它不仅提供提示词和规范，还提供项目事实源、任务追踪、执行阶段、审批边界与质量门禁。

## 能力闭环

**需求输入 → 工程检查 → PRD → 页面规格 → Design System → 架构 → 任务拆分 → 原生实现 → 自动验证 → 代码审查 → 交付报告**

## 目录

```text
ai-app-development-skill/
├── SKILL.md
├── README.md
├── references/          # 设计、平台、架构、质量规范
├── templates/           # PRD、页面、任务、验收模板
├── examples/            # iOS / Android 示例
├── workflows/           # 从需求到交付的可执行工作流
└── schemas/             # 项目 Manifest 示例与字段说明
```

## 快速开始

### ChatGPT
1. 上传 ZIP 或文件夹。
2. 让 ChatGPT 先阅读 `SKILL.md`。
3. 提供需求、截图、设计稿或项目文件。
4. 要求先生成规格与任务计划，不要直接跳到大规模代码生成。

### Codex
将本技能放在 Codex 能读取的位置，或将 `SKILL.md` 作为项目级指令。首次执行使用 `workflows/00-project-bootstrap.md`；日常实施使用 `workflows/01-autonomous-implementation.md`。

## 推荐启动指令

```text
请先完整阅读 AI App Development Skill V4.0 的 SKILL.md。
本次任务先执行 Intake 和 Inspect，不要立即修改代码。
分析项目现状、用户目标、平台、限制和风险，建立需求追踪关系。
输出 PRD、页面清单、状态矩阵、技术方案和分阶段任务计划。
在我确认高影响方案后，再逐阶段实施、测试、审查和汇报。
```

## 重要原则
- 以真实项目和实际 SDK 为准，不虚构 API。
- 保护 Git 未提交变更。
- 不擅自重构或改变用户明确要求保留的布局与业务逻辑。
- iOS 与 Android 业务一致、交互原生。
- 未执行的测试必须如实标记。
