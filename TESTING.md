# Bika 测试说明

## 目标

- 默认使用 Mock 与本地 fixture，不访问真实后端、不依赖真实账号。
- 本地与 CI 共用同一套 `xctestplan`、`scheme` 与脚本入口。
- 回归目标不是只看“能不能编译”，而是同时覆盖核心逻辑和主交互链路。
- macOS target 通过 `BikaMacosTests` 覆盖核心逻辑，并保留本地 build/run smoke 验证作为启动基线。

## 测试分层

### 1. Unit

- 目标：验证 ViewModel、Support、Network 等核心逻辑。
- 对应 target：`bikaTests`
- 对应 test plan 配置：`Unit`
- 当前重点覆盖：
  - `APIClient` 业务错误、401、无 token、解码错误、请求头
  - `AuthViewModel` 登录、登出、token 校验回退
  - `SearchViewModel` 搜索关键词 trim、分页持久化
  - `ComicPager` 连续分页：两端加载、去重、失败重试、跳页与返回、当前页判定
  - `ComicResultsViewModel` 统一分页列表的排序、恢复与作者页统计补全
  - `CommentsViewModel` / `ChildCommentsViewModel` 的分页边界与失败路径
  - `CommentModels` 的关键字段严格解码、非关键字段宽容降级
  - `ReaderViewModel` 的章节切换、旧任务失效、模式持久化
  - `ReadingProgressManager` 的保存、读取、删除
  - `SettingsViewModel` 的持久化与诊断信息
  - `Media.imageURL` 的路径规范化
  - `ReaderResizeTests`：窗口尺寸变化时阅读器的位置、整页适配与图片保留
  - `ReaderSpreadTests`：双页配对、折痕避让与翻页设置的保存
  - `ReaderExperienceTests`：进度条跟手、顶栏避让状态栏、从哪里继续读、章节已读与搜索历史
  - 漫画翻译：识别流水线（合成页 fixture）、检测器与 manga-ocr 路径、识别队列、翻译缓存与页面翻译器、译文排版与覆盖层
- 漫画翻译的模型测试需要本机转换的模型（`bika/MangaModels/`，见 `tools/models/README.md`）：没有模型时跳过（CI 即如此），模型存在但加载失败时报错而不是跳过。
- 系统翻译在模拟器上不可用（所有语言对都是 `unsupported`），相关测试在模拟器上跳过；翻译逻辑用假引擎测试。

### 2. UI Smoke

- 目标：验证主用户路径没有因为重构而回归。
- 对应 target：`bikaUITests`
- 对应 test plan 配置：`UI Smoke`
- 当前重点覆盖：
  - 搜索、翻页、排序、详情返回
  - 评论页与子评论页可打开且不会死循环
  - 阅读器进度保存与重启恢复
  - 设置页图片质量持久化与 mock 请求回传
  - 阅读器在旋转、切换滚动/翻页后仍停在页码所示的那一页（`longChapter` 场景，12 张带页码的测试页）
  - 进度条跳页；从右往左翻页时旋转后位置不变
  - 章末续读下一章并标记已读；首页继续阅读与最近搜索

### 3. macOS Unit

- 目标：验证 macOS target 下的认证、网络路径构造、阅读历史等核心逻辑。
- 对应 scheme：`BikaMacos`
- 对应 target：`BikaMacosTests`
- 运行入口：`./scripts/test.sh mac-unit`
- 当前重点覆盖：
  - 失效 token 校验失败后清理认证态与本地 token
  - URL query/path 特殊字符编码
  - 清空阅读历史时同步清理列表、进度和详情选择

### 4. macOS Build Smoke

- 目标：验证 `BikaMacos` app bundle 可以构建并启动。
- 对应 scheme：`BikaMacos`
- 运行入口：`scripts/build_and_run.sh`
- 当前重点覆盖：
  - macOS target 编译通过
  - app bundle 可以启动

## 环境要求

- Xcode：`26.5`
- Command Line Tools：与 Xcode 版本保持一致
- 模拟器：默认 `iPhone 17`
- iOS Runtime：可运行 `iPhone 17` 的最新 Simulator Runtime
- 检查 iPhone Duo（折叠屏）布局需要 Xcode `27.1` 以上及 `iPhone Duo` 模拟器；用更早的 SDK 编译，应用不会铺满内屏。阅读器改动请在合上、展开横放、展开竖放三种姿态下各看一遍
- macOS 运行目标：`My Mac`

## 目录约定

- 工程：`./bika.xcodeproj`
- 测试计划：`./bika.xctestplan`
- macOS 测试 target：`./BikaMacosTests`
- 脚本：`./scripts/test.sh`
- macOS 脚本：`./scripts/build_and_run.sh`
- 结果目录：`./artifacts/test-results`
- DerivedData：`/tmp/bika-derived`
- macOS Unit DerivedData：`/tmp/bika-derived-mac`
- macOS Build Smoke DerivedData：`/private/tmp/bika-mac-run-derived`

## 本地执行

首次使用可先给脚本执行权限：

```bash
chmod +x ./scripts/test.sh
```

常用命令：

```bash
./scripts/test.sh unit
./scripts/test.sh ui-smoke
./scripts/test.sh mac-unit
./scripts/test.sh all
./scripts/test.sh build-for-testing
./scripts/test.sh clean
./scripts/build_and_run.sh --verify
```

## 可选环境变量

```bash
SIMULATOR_NAME="iPhone 17"
DERIVED_DATA_PATH="/tmp/bika-derived"
MAC_DERIVED_DATA_PATH="/tmp/bika-derived-mac"
RESULTS_DIR="./artifacts/test-results"
BUILD_CONFIGURATION="Debug"
MAC_SCHEME_NAME="BikaMacos"
MAC_DESTINATION="platform=macOS"
```

常见覆写示例：

```bash
SIMULATOR_NAME="iPhone 17 Pro" ./scripts/test.sh unit
```

## 脚本行为

测试脚本见 [scripts/test.sh](scripts/test.sh)。

它做了这些事情：

- 显式检查目标模拟器是否存在
- iOS 测试统一使用 `bika.xctestplan`
- `unit` 与 `ui-smoke` 默认都会先执行 `build-for-testing`
- `ui-smoke` 会在执行前主动准备模拟器状态
- `mac-unit` 使用 `BikaMacos` scheme 和 `BikaMacosTests` target，不依赖 iOS Simulator
- 输出 `xcresult` 到 `artifacts/test-results`

## Mock 策略

测试模式由 `AppDependencies` 接管，切换到测试依赖：

- `MockURLProtocol`
- `SmokeFixtureRouter`
- 测试专用 `UserDefaults` suite
- `FixtureImageDataLoader`
- Mock 已登录态和可重置的持久化状态

这意味着：

- Unit 不依赖外网
- UI Smoke 不依赖真实账号
- 两台机器跑同一套脚本时结果更稳定

## 结果产物

- Unit：`artifacts/test-results/unit.xcresult`
- UI Smoke：`artifacts/test-results/ui-smoke.xcresult`
- macOS Unit：`artifacts/test-results/macos-unit.xcresult`

最新一轮本地验证时间：

- `2026-06-25`
- `./scripts/test.sh unit` 通过
- `./scripts/test.sh mac-unit` 通过

## CI

CI 配置位于 [ios-tests.yml](.github/workflows/ios-tests.yml)。

当前包含三个 job：

- `unit`
- `ui-smoke`
- `mac-unit`

三个 job 都会上传 `xcresult`，便于失败后定位。

## 日常维护建议

- 提交 PR 前至少跑 `./scripts/test.sh unit`
- 改动分页列表、详情、评论、阅读器或设置时，建议跑 `./scripts/test.sh all`
- 改动 macOS target 时至少跑 `./scripts/test.sh mac-unit` 和 `./scripts/build_and_run.sh --verify`
- 新增分页列表页时，优先复用统一分页模式，再补共享行为测试
- 新增模型解码时，明确“关键字段”和“降级字段”的边界，并补单测
