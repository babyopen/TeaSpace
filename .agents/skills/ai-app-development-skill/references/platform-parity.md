# Platform Parity｜iOS 与 Android 双平台一致性

## 1. 一致的是产品，不是像素
双平台应保持：
- 核心功能范围
- 业务规则
- 数据定义
- 内容层级
- 关键流程结果
- 错误语义与状态含义

允许且通常应该不同：
- 导航组件
- 系统返回行为
- 菜单与弹层
- 权限请求时机和样式
- 系统栏与边到边处理
- 选择器、分享、键盘和系统服务

## 2. 平台映射示例

| 产品意图 | iOS 常见实现 | Android 常见实现 |
|---|---|---|
| 主导航 | TabView | NavigationBar / NavigationRail |
| 层级导航 | NavigationStack | Navigation Compose |
| 临时任务 | Sheet | Modal Bottom Sheet |
| 菜单 | ContextMenu / Menu | DropdownMenu |
| 系统分享 | ShareLink / Share Sheet | Sharesheet / Intent |
| 日期选择 | 原生日期选择器 | Material Date Picker |
| 无障碍 | VoiceOver | TalkBack |

具体选择需结合平台版本和产品上下文。

## 3. 双平台验收
- 同一需求 ID 在两个平台均有实现或明确标注不适用。
- 核心流程步骤可以不同，但最终业务结果一致。
- 断网、权限拒绝、会话过期等状态语义一致。
- UI 不强求逐像素一致，遵循各自平台习惯。
- 对平板、折叠屏、横屏和多窗口分别验收。

## 4. 禁止做法
- 把 iOS Tab Bar 原样复制到 Android。
- 把 Material 3 NavigationBar 原样复制到 iOS。
- 为追求代码复用而牺牲平台可用性。
- 两个平台分别实现不同的业务规则而没有产品决策依据。
