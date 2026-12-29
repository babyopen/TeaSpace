# iOS Liquid Glass 设计与 SwiftUI 实施指南

## 1. 设计基准

- 平台：iOS / iPadOS。
- 语言：Swift。
- UI：SwiftUI 优先；只有在确有必要时使用 UIKit 互操作。
- 设计规范：Apple Human Interface Guidelines。
- 视觉语言：Apple Liquid Glass，按当前 Xcode、SDK 和部署目标支持情况实现。

注意：不要把“iOS 27”或其他未来系统版本当作某个 API 一定存在的证明。实施前核对项目实际 SDK、可用性标注和官方文档。

## 2. Liquid Glass 的使用原则

Liquid Glass 适合强调导航和交互控件的层级，不应把整张页面都变成玻璃。

推荐使用位置：
- Tab Bar / 导航控件
- Toolbar / 工具栏
- 菜单和弹出控件
- 浮动操作入口
- 少量需要突出层级的交互面板

内容区域建议：
- 文章、列表、表格和主要信息优先使用清晰、稳定的背景。
- 普通卡片不必全部玻璃化。
- 玻璃层后方内容复杂时，优先保证文字对比度。
- 避免叠加多层透明模糊，避免影响性能和可读性。

## 3. 常用概念

| 术语 | 解释 |
|---|---|
| Liquid Glass | Apple 的液态玻璃设计语言 |
| Translucency | 半透明 |
| Material | 系统材质 |
| Blur | 模糊 |
| Vibrancy | 使玻璃表面上的内容保持清晰、有活力的呈现 |
| Lensing | 类透镜的光学视觉效果 |
| Specular Highlight | 镜面高光 |
| Edge Highlight | 边缘高光 |
| Depth Layering | 空间层次 |
| Floating Control | 悬浮控件 |
| Adaptive Appearance | 随环境变化的外观适配 |

Regular / Clear 等材质概念应根据 Apple 当前设计文档和 API 的具体定义使用，不要自行创造与官方 API 不对应的枚举值。

## 4. 常见 SwiftUI 组件术语

| 中文 | SwiftUI 相关概念 |
|---|---|
| 导航栈 | NavigationStack |
| 标签页容器 | TabView |
| 工具栏 | toolbar |
| 安全区域 | safeAreaInset / Safe Area |
| 滚动视图 | ScrollView |
| 列表 | List |
| 网格 | LazyVGrid / LazyHGrid |
| 弹出层 | popover |
| 底部面板 | sheet |
| 对话框 | alert / confirmationDialog |
| 上下文菜单 | contextMenu |
| 动画 | withAnimation / animation |
| 状态 | @State |
| 可观察模型 | @Observable / ObservableObject（按项目版本选择） |
| 环境依赖 | @Environment |
| 数据绑定 | @Binding |

## 5. Liquid Glass 组件设计检查表

### 浮动底部导航
- 使用平台适合的系统导航模式。
- 3–5 个顶层目的地通常较易理解，但根据产品信息架构决定。
- 图标优先使用 SF Symbols。
- 选中状态必须清晰，不仅依靠颜色表达。
- 不遮挡滚动内容和底部操作。
- 正确处理 Safe Area 和 Home Indicator。
- iPad 上评估是否应使用侧边栏或更适合大屏的导航形式。

### 顶部工具栏
- 仅放置高频、当前上下文相关操作。
- 避免塞入过多图标。
- 图标按钮应提供可访问性标签。
- 标题和操作在不同尺寸下保持合理布局。

### 搜索控件
- 明确搜索范围、提交方式、清除行为和空结果状态。
- 键盘出现时正确处理布局。
- 提供可访问性标签和适当的输入提示。

## 6. 可访问性和适配

必须检查：
- Light Mode / Dark Mode
- Dynamic Type
- Reduce Motion
- Reduce Transparency
- Increase Contrast
- VoiceOver 标签和操作说明
- 触控目标尺寸
- iPhone / iPad 布局差异
- 横屏与竖屏
- 安全区域和键盘避让

## 7. 给 AI 的实施约束

1. 优先使用当前 SDK 官方提供的 Liquid Glass API。
2. 不要用普通 `.ultraThinMaterial` 或模糊背景宣称实现了完整 Liquid Glass。
3. 不要虚构 API、参数或 modifier。
4. 如果目标 SDK 不支持某个效果，说明限制并提供兼容实现。
5. 对系统控件优先采用原生实现，不要无必要地自绘替代。
6. 对自定义玻璃组件进行深色背景、浅色背景和高对比度测试。
7. 提供最低系统版本与 API 可用性说明。

## 8. 推荐提示词

“请使用 SwiftUI 为此页面设计符合 Apple Human Interface Guidelines 的 iOS 界面，并在当前 SDK 支持的范围内采用 Liquid Glass。玻璃效果优先用于导航和交互控件，内容区域保持清晰易读。请先核对部署目标和 API 可用性，不得虚构 API。请实现完整的加载、空、错误、禁用和交互状态，并适配深色模式、Dynamic Type、Safe Area 和 iPad。”
