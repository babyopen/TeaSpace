# 示例：Android Compose 页面实施规格

## 页面：内容首页
**目标**：展示最近内容，提供搜索、筛选和创建入口。

### 结构
1. 系统状态栏与 Window Insets。
2. Top App Bar：标题与上下文操作。
3. Search Bar：进入搜索。
4. 分类 Tab：同级内容切换。
5. LazyColumn：内容列表。
6. NavigationBar：首页、发现、收藏、我的。

### 状态
通过不可变 `HomeUiState` 表达 Loading、Content、Empty、Error、Offline。
用户动作以事件形式交给 ViewModel；一次性导航和提示使用明确的 effect 通道。

### Compose 组织建议
- `HomeRoute`：连接 ViewModel 与页面。
- `HomeScreen`：纯 UI 组合。
- `HomeViewModel`：状态和事件。
- `ContentRepository`：数据访问。
- `ContentItem`：列表项。
- `AppNavigation`：导航定义。

### 验收
- Back 行为正确。
- Window Insets 不遮挡内容。
- LazyColumn 使用稳定 key。
- 字体缩放、TalkBack、深色主题可用。
- 不同宽度设备采用合理导航形态。

## V3.0 补充要求

按 `SKILL.md` 的完整工作流执行，并使用 `templates/` 中的页面规格、任务计划和验收模板。所有需求应建立 ID 追踪关系；双平台保持业务一致，但分别遵循各自原生交互规范。
