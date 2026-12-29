# App 技术架构与目录组织

## 1. 架构目标
关注可理解性、可测试性、依赖方向、变更成本。不要把某一种架构模式当作所有项目的强制答案。

## 2. 常见分层
- Presentation：页面、组件、UI State、用户事件。
- Domain：业务规则、用例、领域模型（复杂业务时采用）。
- Data：Repository、数据源、DTO、缓存和持久化。
- Platform / Infrastructure：系统能力、网络、文件、通知等。

依赖方向应清晰；UI 不直接耦合具体网络客户端或数据库实现。

## 3. iOS 参考结构
```text
App/
  AppEntry.swift
  AppCoordinator.swift
Core/
  DesignSystem/
  Networking/
  Persistence/
  Utilities/
Features/
  Home/
    Presentation/
    Domain/
    Data/
  Settings/
    Presentation/
    Domain/
    Data/
Resources/
Tests/
```
小型 App 可简化；优先按 Feature 组织，避免无意义地拆成大量层。

## 4. Android 参考结构
```text
app/
  src/main/
    java/.../
      app/
      core/
        designsystem/
        network/
        database/
      feature/
        home/
        settings/
      navigation/
    res/
  src/test/
  src/androidTest/
```
多模块应由构建时间、团队边界、复用和依赖治理需求驱动。

## 5. 状态管理
- UI State 表达页面当前可见状态。
- Event 表达用户动作或外部事件。
- Side Effect 表达导航、弹窗、通知等一次性效果。
- Repository 统一数据访问边界。
- 对并发请求、取消、重复提交和过期结果做明确处理。

## 6. 数据与缓存
定义缓存策略：缓存内容、有效期、刷新条件、离线行为、冲突策略和清理方式。敏感数据采用平台安全存储，不把 token 放在普通偏好设置或日志中。

## 7. 迁移旧项目
- 先建立旧功能与新模块映射表。
- 记录现有行为和页面截图/规格。
- 按垂直功能切片迁移，逐项验收。
- 保留兼容性边界，避免一次性替换所有功能。
- 对数据库、文件格式、URL scheme 和外部集成制定迁移方案。
