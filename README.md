# Tea Space（Web + iOS 纯原生 SwiftUI + Android Capacitor）

Tea Space 已完成模块化 Web 端、**iOS 纯原生 SwiftUI 完整版（XcodeGen + Liquid Glass 分层规范）**、**Android Capacitor 打包工程**，以及 **GitHub Actions 双端自动出包流水线**。

## 目录结构

```text
.
├── index.html                  # Web 入口页面（PWA 支持）
├── manifest.json               # Web App 清单
├── css/                        # 设计令牌与液态玻璃样式
├── js/                         # 模块化源码（data / beiliao-data / store / ui / app / views）
├── ios-swiftui/                # iOS 纯原生 SwiftUI 完整版（XcodeGen 管理）
│   ├── project.yml             # XcodeGen 工程描述文件
│   ├── TeaSpaceApp.swift   # 应用入口
│   ├── Models.swift            # 与 Web JSON 备份 1:1 兼容的数据模型
│   ├── Store.swift             # 状态持久化、Keychain 密钥存储、飞鹅云打印与离线 AI
│   ├── Theme.swift             # HIG + Liquid Glass 分层修饰器与色板
│   ├── ContentView.swift       # 4 Tab 悬浮导航栏 + AI 入口
│   ├── Views/                  # Recipes / Inventory / Expiry / Prep / Profile / AIAssistant
│   └── Resources/Assets.xcassets/  # AppIcon (1024x1024) 与 AccentColor
├── android/                    # 旧版原生 Kotlin 参考代码（独立保留，不被 Capacitor 覆盖）
├── capacitor.config.json       # Capacitor 7 配置（android.path = capacitor-android，已启用 CapacitorHttp）
├── package.json                # Capacitor 依赖与同步脚本
├── scripts/                    # sync-web.mjs / ensure-capacitor-*.mjs / build-update-manifests.mjs（OTA manifest 生成）
└── .github/workflows/
    ├── android-capacitor.yml   # 通道 A 唯一发布者：Debug APK + Capacitor OTA 包与双 manifest
    ├── ios-capacitor.yml       # Legacy Capacitor iOS（iOS 14+）无签名 IPA + OTA 预览 artifact
    └── ios-swiftui.yml         # 通道 B：原生 SwiftUI（iOS 17+）无签名 IPA + ios-release.json
```

## 本地运行与构建

### Web 预览
直接用浏览器打开 `index.html`，或启动本地 HTTP 服务（如 `python3 -m http.server`）。

### iOS（XcodeGen + SwiftUI）
```bash
cd ios-swiftui
xcodegen generate
open TeaSpace.xcodeproj
```
- 控制层（悬浮导航栏、AI 按钮、搜索框、筛选胶囊）在 iOS 26+ 自动启用原生 `.glassEffect`，低版本及旧版 Xcode SDK 平滑回退至 `.ultraThinMaterial`。
- 内容层卡片采用半透明语义材质与柔和阴影，避免多层玻璃嵌套。
- 飞鹅云打印 `UKEY` 使用 iOS **Keychain** 安全存储，导出 JSON 备份时默认脱敏不包含密钥。

### Android（Capacitor）
```bash
npm install
npm run build:android:debug
cd capacitor-android && ./gradlew assembleDebug
```
- Capacitor 使用独立的 `capacitor-android/` 目录（已加入 `.gitignore`），不会覆盖 `android/` 下的参考代码。

## GitHub Actions 双通道更新与自动出包

Tea Space 有两条互相独立的更新通道，**不要混用**：

| | 通道 A：Capacitor OTA 热更新 | 通道 B：iOS 原生 SwiftUI IPA |
|---|---|---|
| 适用端 | Android Capacitor 壳、Legacy Capacitor iOS 壳（iOS 14+）内的 Web 资源 | iOS 纯原生 SwiftUI 版（iOS 17+）整包 |
| 更新内容 | 仅 `www/` Web 资源（HTML/CSS/JS），不含原生代码 | 整个 `.app`（Swift 代码 + 资源） |
| 原理 | `@capgo/capacitor-updater` 手动模式（`capacitor.config.json` 中 `autoUpdate: false`）：App 拉 manifest 判新 → 下载 zip → SHA-256 校验 → 切换 bundle → 启动 `notifyAppReady()` 确认，未确认则插件自动回滚（见 `js/ota.js`） | GitHub Actions 在 macOS runner 上 `xcodebuild` 无签名构建真机 `.app`，打包为未签名 IPA 发布到 Release；App 内检查 `ios-release.json` 后引导用户下载 IPA 并**自签安装**，无法在 App 内静默替换原生代码（iOS 系统限制） |
| 发布者 | **只有** `android-capacitor.yml` 向 Release 发布 OTA 资产（单写者，见下） | `ios-swiftui.yml` 向 Release 发布 IPA + `ios-release.json` |
| 判新清单 | `capacitor-manifest.json`（新名）+ `update-manifest.json`（兼容旧名，字段一致） | `ios-release.json` |
| 何时必须整包重装 | 新增/升级原生插件、改 `capacitor.config.json`、改权限/图标/原生工程时 OTA 无效，必须装新 APK / Legacy IPA | 每次原生更新都要重新自签安装新 IPA |

Legacy Capacitor iOS 壳本身走 `ios-capacitor.yml` 出整包 IPA（`TeaSpace-Legacy-...`），壳内 Web 资源与 Android 共用通道 A 的 OTA 包。

### 资产命名（Release tag 为 `v{APP_VERSION}`，版本号取自 `js/data.js` 的 `APP_VERSION`）

| 资产 | 来源 workflow | 说明 |
|---|---|---|
| `TeaSpace-v{版本}-b{构建号}-debug.apk` | android-capacitor | Android Debug APK（debug 签名，仅供自用分发） |
| `www-update.zip` | android-capacitor | OTA Web 资源包，zip 根目录即 `index.html` |
| `capacitor-manifest.json` | android-capacitor | OTA 判新清单（新客户端优先读此名） |
| `update-manifest.json` | android-capacitor | 同上，兼容已装旧版客户端的默认更新源 |
| `TeaSpace-v{版本}-b{构建号}-unsigned.ipa` | ios-swiftui | 原生 SwiftUI 未签名 IPA（iOS 17+），**无 `Legacy` 字样** |
| `ios-release.json` | ios-swiftui | 原生版判新清单，`ipaUrl` 精确指向上一行 IPA |
| `TeaSpace-Legacy-v{版本}-b{构建号}-unsigned.ipa` | ios-capacitor | Legacy Capacitor 未签名 IPA（iOS 14+），与原生版严格区分 |

构建号 `bN` 由各 workflow 扫描当前 tag 已有同类资产自动 +1，三类资产计数互相独立、数字可以不一致，属正常现象。OTA 的 `bundleVersion` 以 Android 构建号为准（`{版本}-b{构建号}`）。

### 分支防误发布（重要）

- 三条 workflow 的正式 Release 发布 step 全部带 `if: github.ref == 'refs/heads/main'`：**只有 main 能创建/覆盖正式 Release**。
- 功能分支无论 push 还是在 Actions 页面手动 `workflow_dispatch`，都只生成 artifact（保留 30 天），不会触碰正式 Release；日志会打印 notice 说明。
- 反之，在 **main 上手动 `workflow_dispatch` 等于正式发布**，操作前确认版本号与更新说明无误。
- push 到 main 时按路径自动触发：Web 资源变更触发 android + ios-capacitor，`ios-swiftui/**` 触发 ios-swiftui，`js/data.js`（改版本号）三条都会触发。

### 发布流程

1. 功能分支开发 → 手动 `workflow_dispatch` 该分支 → 下载 artifact 核对（APK/IPA 可装、manifest 字段与 SHA-256 正确；预览与正式的区别在是否上传 Release，不在 `channel`（`channel` 是通道标识，恒为 `capacitor-ota` / `ios-swiftui`））。
2. 合并到 main（或在 main 手动 dispatch，可填 `changelog` 输入；push 触发时 changelog 取 HEAD 提交信息）。
3. 等三条 workflow 全部跑完，打开对应 tag 的 Release 核对资产齐全（见上表）。中途 `releases/latest/download/...` 可能暂时缺资产，属正常，勿在未齐时通知用户更新。
4. 客户端验证：Capacitor 壳内「检查更新」应提示新 bundle 并可下载应用；原生版应能读到 `ios-release.json` 并跳转下载新 IPA。

### Manifest 配置

默认更新源（`latest` 指向最新 Release，免改客户端地址）：

```text
https://github.com/babyopen/TeaSpace/releases/latest/download/capacitor-manifest.json
https://github.com/babyopen/TeaSpace/releases/latest/download/update-manifest.json   # 兼容旧名，当前 js/ota.js 默认值
https://github.com/babyopen/TeaSpace/releases/latest/download/ios-release.json
```

也可在 App 内「高级：自定义更新源」填入自托管的 HTTPS manifest 地址；自托管时 **zip 与 manifest 必须整套同源发布**（manifest 内的 `sha256` 必须与同批 zip 一致），不要只替换其中一个。

`capacitor-manifest.json` / `update-manifest.json` 主要字段：`channel`（恒为 `capacitor-ota`，客户端据此拒绝串通道清单）、`version`/`appVersion`、`build`/`buildNumber`、`bundleVersion`、`tag`、`zipUrl`、`sha256`（及别名 `checksum`）、`minimumSupportedVersion`（OTA 清单中表示最低原生壳版本，低于此不应应用该 OTA、须先整包升级；当前发布时取当前版本号）、`changelog`、`releaseUrl`、`releaseDate`/`publishedAt`。

`ios-release.json` 字段：`channel`（恒为 `ios-swiftui`）、`version`、`build`、`releaseDate`、`changelog`、`ipaUrl`、`releaseUrl`、`minimumSupportedVersion`（最低仍受支持的**已安装 App 版本**，低于此版本提示/强制更新；空字符串=不设下限，手动 dispatch 时可通过输入填写；与最低 iOS 系统版本 17.0 不是一回事）。功能分支预览 artifact 里的 `ios-release.json` 中 `ipaUrl` 是 main 发布后的预期地址，预览阶段尚不可下载。

双通道 manifest 由 `scripts/build-update-manifests.mjs` 生成，workflow 调用约定如下（带 `--zip` 时脚本计算 zip 的 SHA-256 并同时写出两个 OTA manifest、字段一致；带 `--ipa-name` 时写出 `ios-release.json` 并校验 IPA 名必须符合 SwiftUI 命名、拒绝 Legacy 名）：

```bash
# 通道 A（android / ios-capacitor 预览）
node scripts/build-update-manifests.mjs \
  --version <APP_VERSION> --build <BUILD_NUMBER> \
  --repo <owner/repo> --tag v<APP_VERSION> \
  --zip artifacts/www-update.zip --out-dir artifacts \
  --changelog-file artifacts/changelog.md \
  --server https://github.com --channel capacitor-ota \
  --minimum-supported-version <APP_VERSION>

# 通道 B（ios-swiftui，不带 --zip）
node scripts/build-update-manifests.mjs \
  --version <APP_VERSION> --build <BUILD_NUMBER> \
  --repo <owner/repo> --tag v<APP_VERSION> \
  --out-dir ios-swiftui/build \
  --changelog-file ios-swiftui/build/ios-changelog.md \
  --server https://github.com --channel ios-swiftui \
  --ipa-name TeaSpace-v<版本>-b<构建号>-unsigned.ipa \
  --minimum-supported-version <最低支持版本，可空>
```

脚本缺失时 workflow 会打印 warning 并用内联兜底生成同字段双 manifest，流水线不断；无论哪条路径，发布前都有自检 step 校验双 manifest 存在、JSON 合法、`appVersion` 匹配、`sha256` 与 zip 实际一致、`zipUrl` 以 `/www-update.zip` 结尾，自检不过则整条流水线失败、不发布。

**OTA 单写者取舍**：`ios-capacitor.yml` 也会打包 `www-update.zip` + 双 manifest，但只作为名为 `TeaSpace-iOS-Legacy-OTA-preview-...` 的 artifact 供核对，**永不向 Release 上传**。因为它与 android 并行时构建号来源不同、zip 字节（时间戳）不同，若双写同一 manifest/zip 且 `--clobber` 覆盖非原子，客户端可能拿到 A 的 manifest 配 B 的 zip 而 SHA-256 校验失败。正式 OTA 唯一发布者是 `android-capacitor.yml`；若只手动跑了 ios-capacitor，OTA 不会更新，需再在 main 跑 android-capacitor。救急手动发布时 zip 与双 manifest 必须整套一起上传，事后在 main 重跑 android-capacitor 恢复单写者状态。

### 自签 IPA 与 iOS 签名限制

- Release 里的两个 IPA 都是**未签名**包（`CODE_SIGNING_ALLOWED=NO`），不能直接点开安装，必须用自己的 Apple ID / 证书重签名后安装，常用工具：AltStore、Sideloadly（自签侧载），TrollStore 仅适用于特定旧 iOS 版本。
- 免费 Apple ID 自签通常 **7 天过期**需重新签名/刷新，且可侧载 App 数量有限；付费开发者账号签名有效期更长。签名过期后 App 打不开但数据一般保留，重新自签同 Bundle ID 的包覆盖安装即可。
- 自签时注意区分：`TeaSpace-v...-unsigned.ipa` 是原生 SwiftUI 版（iOS 17+），`TeaSpace-Legacy-v...-unsigned.ipa` 是 Capacitor 壳（iOS 14+），装错会出现功能/界面不一致；`ios-release.json` 的 `ipaUrl` 只指向原生版，严防误取 Legacy。
- 本流水线不做 App Store / TestFlight 分发（需付费开发者账号与审核），也不内置任何证书；不要把企业证书等签名材料提交进仓库。部分需要 entitlement 的能力（推送、iCloud 等）在免费自签下可能不可用，属 Apple 平台限制，非构建故障。

### 失败处理

| 现象 | 处理 |
|---|---|
| workflow 在 manifest 自检 step 失败 | 看日志中哪个字段不符（版本/SHA/zipUrl），修脚本或源码后重跑；自检失败不会发布坏包 |
| 客户端检查更新报 404 / 清单请求失败 | 多为新 tag 的 Release 资产尚未齐（某条 workflow 还在跑或失败），等齐或重跑失败的 workflow；确认 `latest` 指向的 Release 含对应 manifest |
| OTA 下载后校验失败 / 应用后回滚 | manifest 与 zip 不是同批（常见于手动只传了其中一个）：在 main 重跑 android-capacitor 整套重发；已应用坏包可在 App 内恢复内置版本（reset to builtin） |
| 同版本重发后客户端没提示更新 | 同 `appVersion` 靠 `sha256` 区分新包，确认 Release 上 manifest 的 `sha256` 已变化且客户端未缓存旧清单（检查更新带时间戳防缓存） |
| Release 资产构建号跳号/不一致 | 三类资产独立计数、功能分支构建也会占用预期号，属正常；以资产文件名与 manifest 为准 |
| IPA 安装失败 / 打开闪退 / 提示不受信任 | 先确认装的是对应 iOS 版本的包（原生 17+ / Legacy 14+），再查自签是否过期、是否在系统设置中信任开发者 |
| 快速连续 push 后某次构建被取消 | 同 workflow 同分支 `concurrency` 会取消旧运行，只保留最新；跨 workflow 写同一 tag 的不同资产互不覆盖（OTA 仅 android 写） |

### Secrets 与权限

- 三条 workflow 只用自动注入的 `GITHUB_TOKEN`（`permissions: contents: write`，用于创建 Release 与上传资产），**不需要任何额外 Secret**，仓库里也不存签名证书。
- 功能分支运行时 token 同样带 `contents: write`，防误发布靠发布 step 的 main 条件 + 代码评审把关；改 workflow 文件本身应走 PR 评审，建议给 main 开分支保护。
- 向仓库推送 `.github/workflows/*.yml` 的变更需要带 `workflow` 权限的凭据（PAT 需 `workflow` scope、GitHub App 需 workflows 写权限），普通 contents 写权限推不动 workflow 文件，属 GitHub 平台规则。

## 数据兼容说明
- Web 端与 SwiftUI 端共用主键 `teaspace_manager_v1`（旧版 `milktea_manager_v1` 仅作一次性迁移读取）与 JSON 备份字段（支持小数库存、效期 `分钟/小时/天` 与 `当天打烊`、`expiryWarningMinutes`、`prepCategories`、`ingredientSnippets`、`stepSnippets`、`ai`），旧版备份文件可直接导入并兼容兜底。
