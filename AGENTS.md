# AGENTS.md — Tea Space 项目入口索引

本文件仅作为 AI 协作工具的轻量入口索引，具体规则与事实源以以下文档为准（避免重复维护）：

- **开发红线与三端契约**：[`PROJECT_RULES.md`](PROJECT_RULES.md)
  - 禁止内联事件、禁止悬停装饰、禁止不安全 `innerHTML` 渲染、禁止静默丢数据、禁止擅自引入外部依赖、禁止伪造验证结果、禁止擅自提交/发布。
- **SwiftUI & Liquid Glass 设计规范**：[`DESIGN_GUIDELINES.md`](DESIGN_GUIDELINES.md)
  - 玻璃材质仅用于浮动导航与可交互控件层；列表/卡片/分组标题保持轻量半透或语义实底；必须支持深浅色、`accessibilityReduceTransparency`、`colorSchemeContrast`、`accessibilityReduceMotion`。
- **需求规格与事实源**：[`app-spec/requirements.md`](app-spec/requirements.md)、[`app-spec/tasks.md`](app-spec/tasks.md)

## 常用本地校验命令

- Web 核心回归：`/opt/homebrew/bin/node scripts/test-core.js`
- iOS Swift 语法解析：`swiftc -parse <modified.swift>`（无完整 Xcode 环境时需如实注明未执行 `xcodebuild` 编译与真机验收）
