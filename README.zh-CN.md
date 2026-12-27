<div align="center">
  <img src="bika/Assets.xcassets/AppIcon.appiconset/HEP2h4pbcAETSfB-2.jpeg" width="104" alt="Bika app icon" />
  <h1>Bika</h1>
  <p>
    <strong>一个基于 SwiftUI 的 iOS 与 macOS 漫画阅读项目</strong>
  </p>
  <p>
    把浏览、搜索、阅读、评论、收藏和进度恢复串成一条顺滑的跨端使用链路。
  </p>
  <br />
  <p>
    <a href="README.md"><kbd>English</kbd></a>
    <a href="TESTING.md"><kbd>测试说明</kbd></a>
    <a href="CLOUD_HISTORY_SYNC.md"><kbd>云端历史同步</kbd></a>
    <a href="bika项目文档.md"><kbd>项目文档</kbd></a>
  </p>
  <p>
    <img src="https://img.shields.io/badge/iOS-18.0%2B-0A84FF?style=flat-square&logo=apple&logoColor=white" alt="iOS 18.0+" />
    <img src="https://img.shields.io/badge/macOS-14.0%2B-5E5CE6?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
    <img src="https://img.shields.io/badge/SwiftUI-%40Observable-FF6B8A?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI @Observable" />
    <img src="https://img.shields.io/badge/Tests-Mock--first-2F7D5C?style=flat-square" alt="Mock-first tests" />
  </p>
</div>

---

## 下载与安装

当前版本：

| 平台 | 版本 | 安装包 |
| --- | --- | --- |
| iOS | `v1.3.0` | 未签名 IPA |
| macOS | `v1.0` | DMG |

两个平台的安装包均可在 [GitHub Releases](https://github.com/noasse/Bika-iOS/releases) 下载。

### iOS 安装

从对应的 iOS Release 下载 `Bika-iOS-*-unsigned.ipa`。该 IPA 未签名，需要使用自己的 Apple 证书签名，或通过兼容的侧载方案安装。

### macOS 安装

1. 下载并打开 macOS DMG。
2. 将 `BikaMacos.app` 拖入 `/Applications`。
3. 从 `/Applications` 打开应用。

如果 Gatekeeper 阻止应用运行，请先前往 **系统设置 > 隐私与安全性 > 仍要打开**。对于从本仓库下载且确认可信的安装包，也可以移除隔离属性：

```bash
sudo xattr -r -d com.apple.quarantine /Applications/BikaMacos.app
```

macOS 版本目前采用手动更新。发布新版本后，请前往 GitHub Releases 下载新的 DMG。

## 为什么是 Bika

Bika 不是只展示几个独立页面的 Demo，而是围绕真实阅读流程搭建的完整客户端。它覆盖从发现内容到长时间阅读的核心体验，同时让 iOS 与 macOS 在重叠用户流程上保持一致。

| 阅读体验 | 桌面体验 | 工程形态 |
| --- | --- | --- |
| 分类、排行榜、搜索、详情、评论、收藏、历史记录和阅读进度恢复。 | 原生 macOS 侧边栏、紧凑详情页、独立阅读器窗口和单例评论窗口。 | SwiftUI、`@Observable`、async/await 网络层、可注入依赖、共享分页模式和 fixture 测试。 |

## 功能亮点

| 模块 | 能力 |
| --- | --- |
| 内容发现 | 分类、排行榜、推荐、标签、作者，以及支持排序的搜索结果；列表往下滑自动接上下一页，右侧竖条可翻页、选页，并回到上次的位置。首页可继续阅读，搜索会记住最近的关键词。 |
| 阅读器 | 横向翻页与纵向滚动两种阅读模式，稳定的图片尺寸与缓存，持久化章节和页码，读到章末可接着读下一章，并支持继续阅读。 |
| iPhone Duo | 适配折叠屏：展开横放时列表与详情左右分栏、阅读器双页显示并避开折痕；半折时下半屏变成操作台；旋转和开合都不丢位置。 |
| 社区 | 评论与子评论浏览，串联点赞和回复动作。 |
| 书架 | 收藏、历史记录、主题模式、图片质量和内容过滤设置。 |
| 云端同步 | 可选的私人云端历史同步，让 iOS 与 macOS 共用自建 HTTPS 服务端。 |
| 漫画翻译（实验） | iOS 26+：识别日文生肉页面上的文字，在本机翻译成简体中文或英文，并显示在原文位置。默认关闭。 |
| macOS | 侧边栏导航、独立阅读器窗口、瀑布阅读、触摸板横向翻页、单页双指缩放和独立评论窗口。 |

## 架构概览

```mermaid
flowchart LR
  API["Network\nAPI Client + 签名"] --> VM["ViewModels\n状态 + 异步流程"]
  VM --> UI["SwiftUI Views\n页面 + 组合"]
  Support["Support\n存储 + 依赖 + Mock"] --> VM
  Support --> UI
  Shared["Shared Models\n响应 + 解码"] --> API
  Shared --> VM
  Mac["BikaMacos\n桌面 Store + 窗口"] --> Support
  Mac --> UI
```

### 统一的分页漫画结果模式

分类、搜索、作者、标签和收藏列表复用同一套分页逻辑，而不是每个页面各自维护一份独立状态机。`ComicPager` 把各页接成一条连续的列表：在两端继续加载、跨页去重、失败可重试、跳页后可返回。宽屏上 `ComicSplitView` 把选中的漫画放在列表旁边，其他情况下推入详情页。

- [ComicPager.swift](bika/ViewModels/ComicPager.swift)
- [ComicResultsViewModel.swift](bika/ViewModels/ComicResultsViewModel.swift)
- [PaginatedComicResultsView.swift](bika/Views/Helpers/PaginatedComicResultsView.swift)
- [ComicSplitView.swift](bika/Views/Helpers/ComicSplitView.swift)

### 组合式详情页结构

漫画详情页已经拆成更清晰的分区组合，让元数据、章节、推荐内容和评论入口更容易维护。

- [ComicDetailView.swift](bika/Views/ComicDetailView.swift)
- [ComicDetailSections.swift](bika/Views/ComicDetailSections.swift)

### 阅读恢复与连续性

阅读器会持久化章节和页码位置，用户可以更自然地回到上次中断的位置。

- [ComicReaderView.swift](bika/Views/ComicReaderView.swift)
- [ReadingProgressManager.swift](bika/Views/Helpers/ReadingProgressManager.swift)

### 可选云端历史同步

云端历史同步默认关闭，仓库不会保存服务器地址、Token 或证书 pin。用户可以在 iOS/macOS 设置页本地填写自建 HTTPS 服务端和 Bearer Token 后启用。使用 Caddy/Let's Encrypt 时证书 SHA-256 pin 可留空，主机名可以是 DuckDNS 或 `<VPS_PUBLIC_IP>.sslip.io`，只有自签名证书才需要填写。配套 VPS 服务会把共享历史记录写入 SQLite 历史库，只保留最新 200 条，并且只暴露 App 需要的 HTTPS API。

- [CloudHistorySync.swift](bika/Support/CloudHistorySync.swift)
- [CLOUD_HISTORY_SYNC.md](CLOUD_HISTORY_SYNC.md)

### 漫画翻译（实验）

设置里默认关闭；开启并选择目标语言、下载系统语言包后，阅读器顶栏的「翻译」开关会把当前页的日文翻译后盖在原文位置（每次打开阅读器默认显示原文）。全部在本机完成，不上传图片：

1. 找文字：[comic-text-and-bubble-detector](https://huggingface.co/ogkalu/comic-text-and-bubble-detector)（Apache-2.0）框出对话框内外的文字。
2. 认文字：[manga-ocr](https://huggingface.co/kha-white/manga-ocr-base)（Apache-2.0）直接读竖排、多列与注音。
3. 翻译：系统 Translation 框架（iOS 26 起可在视图之外创建会话），结果按页缓存。
4. 显示：用对话框原本的底色盖住原文，译文按气泡大小排版，随页面缩放。

两个模型约 290 MB，**不入库**，需在本机转换后再编译，步骤见 [tools/models/README.md](tools/models/README.md)；缺少模型时回退到规则 + Vision 的识别路径。系统翻译在模拟器上不可用，真实译文只能真机查看。

- [MangaPageTextExtractor.swift](bika/Support/MangaTranslation/MangaPageTextExtractor.swift)
- [MangaPageTranslator.swift](bika/Support/MangaTranslation/MangaPageTranslator.swift)
- [MangaTranslationOverlayView.swift](bika/Views/Helpers/MangaTranslationOverlayView.swift)
- [工程设计与进展](docs/translation/2026-10-07-manga-translation-engineering-plan.md)

### macOS Target

macOS 应用代码位于 `BikaMacos/`，复用现有模型、网络层、依赖装配和图片加载基础设施。桌面层使用独立的认证、书架列表、漫画详情、评论、阅读历史和阅读器 Store，用于 split navigation、详情页、设置、阅读历史、屏蔽分类、评论以及独立阅读器窗口。

- [BikaMacosApp.swift](BikaMacos/BikaMacosApp.swift)
- [MacAuthenticationStore.swift](BikaMacos/Stores/MacAuthenticationStore.swift)
- [MacLibraryListStore.swift](BikaMacos/Stores/MacLibraryListStore.swift)
- [MacComicDetailStore.swift](BikaMacos/Stores/MacComicDetailStore.swift)
- [MacLibraryModel.swift](BikaMacos/Stores/MacLibraryModel.swift)
- [MacReaderWindowView.swift](BikaMacos/Views/MacReaderWindowView.swift)
- [MacComicDetailPane.swift](BikaMacos/Views/MacComicDetailPane.swift)

### 可注入依赖与 Mock 测试

应用支持切换到基于 fixture 的依赖配置，方便本地和 CI 做稳定、可重复的验证。

- [AppDependencies.swift](bika/Support/AppDependencies.swift)
- [MockURLProtocol.swift](bika/Support/MockURLProtocol.swift)
- [SmokeFixtureRouter.swift](bika/Support/SmokeFixtureRouter.swift)

## 项目结构

```text
.
├── BikaMacos/              # macOS 应用源代码
├── bika/                   # iOS 与共享应用源代码
├── bikaTests/              # 单元测试
├── bikaUITests/            # UI Smoke 测试
├── scripts/build_and_run.sh # macOS 本地运行/调试入口
├── scripts/test.sh         # 统一本地测试入口
├── TESTING.md              # 测试说明
├── CLOUD_HISTORY_SYNC.md   # 可选同步服务说明
└── bika项目文档.md          # 架构与维护说明
```

`bika/` 目录内部按职责划分：

| 目录 | 职责 |
| --- | --- |
| `Models` | 响应模型与解码规则。 |
| `Network` | 接口定义、API Client、签名与错误类型。 |
| `Support` | 依赖注入、Mock、导航恢复、存储与辅助能力。 |
| `ViewModels` | 页面状态、分页流程与异步业务逻辑。 |
| `Views` | 页面与功能组合。 |
| `Views/Helpers` | 共享 UI、阅读器辅助、分页与图片相关能力。 |

## 快速开始

### 环境要求

| 工具 | 版本或目标 |
| --- | --- |
| Xcode | `26.5`；适配 iPhone Duo 需要 `27.1` 以上 |
| iOS Simulator | `iPhone 17` |
| macOS 运行目标 | `My Mac` |

### 常用命令

```bash
chmod +x ./scripts/test.sh
./scripts/test.sh build-for-testing
./scripts/test.sh unit
./scripts/test.sh ui-smoke
./scripts/test.sh all
./scripts/build_and_run.sh --verify
```

## 测试与 CI

当前仓库默认使用 mock-first 自动化测试，本地和 CI 验证都不依赖真实后端或真实账号。

| 层级 | 作用 |
| --- | --- |
| Unit | 验证 ViewModel、Support 工具、解码与业务逻辑。 |
| UI Smoke | 使用 fixture 数据覆盖核心导航与应用流程。 |
| CI | 在 `push` 和 `pull_request` 上执行 `unit` 与 `ui-smoke`。 |

更多说明见：

- [TESTING.md](TESTING.md)
- [.github/workflows/ios-tests.yml](.github/workflows/ios-tests.yml)

## 后续维护方向

- 保持 iOS 与 macOS 在重叠用户流程上的功能对齐。
- 继续围绕触摸板、键盘和独立窗口优化 macOS 阅读器。
- 继续把更多列表型页面迁到统一的分页结果模式。
- 继续减少在 View 中直接扩散共享单例。
- 持续补强 ViewModel 与 Support 层的单元测试。
- 让关键失败路径保持可见，而不是静默降级。

## License

当前仓库尚未包含许可证文件。
