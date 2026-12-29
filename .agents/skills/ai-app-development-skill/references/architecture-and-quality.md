# App 工程架构、代码质量与验收规范

## 1. 架构原则

建议按职责划分，而不是把所有代码写在一个页面文件中：

- Presentation：页面、组件、UI 状态和用户事件。
- Domain：业务规则、用例和核心模型（适合中大型项目时采用）。
- Data：Repository、数据映射和数据源。
- Networking：API 客户端、请求和响应处理。
- Persistence：数据库、偏好设置和文件存储。
- Design System：颜色、字体、间距、形状和通用组件。

根据项目规模选择合适的架构。小型 App 不需要为了“分层”而建立大量空目录和抽象接口。

## 2. 代码质量要求

- 命名清晰、职责单一。
- 避免重复代码和超长文件。
- 避免硬编码配置、文案和颜色。
- 处理空值、失败、超时和取消。
- 不吞掉异常，不用空 catch。
- 不在 UI 线程执行耗时工作。
- 不泄露密钥、令牌或个人数据。
- 不随意增加第三方依赖。
- 对关键业务逻辑编写测试。
- 对复杂决策添加简洁注释，避免逐行解释显而易见的代码。

## 3. 常见技术名词

| 中文 | 英文 |
|---|---|
| 前端 | Frontend |
| 后端 | Backend |
| 业务逻辑 | Business Logic |
| 数据层 | Data Layer |
| 网络请求 | Network Request |
| 应用程序接口 | API |
| 数据模型 | Data Model |
| 状态管理 | State Management |
| 本地存储 | Local Storage |
| 数据库 | Database |
| 缓存 | Cache |
| 数据同步 | Data Synchronization |
| 异步任务 | Async Task |
| 错误处理 | Error Handling |
| 日志系统 | Logging |
| 权限管理 | Permission Management |
| 推送通知 | Push Notification |
| 后台任务 | Background Task |
| 离线模式 | Offline Mode |
| 单元测试 | Unit Testing |
| UI 测试 | UI Testing |
| 性能优化 | Performance Optimization |
| 内存管理 | Memory Management |
| 崩溃报告 | Crash Reporting |

## 4. 平台技术对照

| 领域 | Android | iOS |
|---|---|---|
| 语言 | Kotlin | Swift |
| UI | Jetpack Compose | SwiftUI |
| 传统 UI | Android Views / XML | UIKit |
| 导航 | Navigation Compose 等 | NavigationStack / NavigationSplitView |
| 异步 | Coroutines / Flow | async/await / AsyncSequence |
| 数据库 | Room 等 | SwiftData / Core Data |
| 网络 | Retrofit / Ktor 等 | URLSession |
| 偏好设置 | DataStore | UserDefaults |
| 安全凭据 | Android Keystore | Keychain |
| 日志 | Logcat | OSLog / Logger |
| 测试 | JUnit / Compose UI Test | XCTest / Swift Testing |

以上是常见选择，不是强制技术清单；具体选择应结合项目版本、团队和需求。

## 5. 验收清单

### 功能
- [ ] 每个按钮均有明确行为。
- [ ] 页面跳转正确。
- [ ] 表单验证完整。
- [ ] 加载、成功、空、错误状态齐全。
- [ ] 错误可恢复时提供重试。
- [ ] 权限拒绝和撤销有处理。
- [ ] 离线和网络失败行为明确。

### UI
- [ ] 视觉层级清晰。
- [ ] 组件间距和圆角统一。
- [ ] 状态栏和安全区域处理正确。
- [ ] 深色模式可读。
- [ ] 动态字体不造成严重布局破坏。
- [ ] 点击区域合理。
- [ ] 动画不妨碍操作。

### 工程
- [ ] 项目成功构建。
- [ ] 无新增严重编译警告。
- [ ] 关键业务逻辑有测试。
- [ ] 无明显内存或性能问题。
- [ ] 日志不包含敏感信息。
- [ ] 依赖和最低系统版本有说明。
- [ ] 变更没有破坏原有功能。

## 6. 对 AI 的最终验收提示词

“请对当前项目进行一次工程级验收。不要只检查 UI 截图。逐项检查构建、页面导航、真实业务逻辑、数据持久化、网络异常、权限、空状态、加载状态、错误状态、深色模式、无障碍、屏幕适配和性能。修复能够确认的问题，并列出无法验证或需要我提供环境才能验证的事项。不要声称未实际运行的测试已经通过。”
