<div align="center">
  <img src="bika/Assets.xcassets/AppIcon.appiconset/HEP2h4pbcAETSfB-2.jpeg" width="104" alt="Bika app icon" />
  <h1>Bika</h1>
  <p>
    <strong>SwiftUI comic reader for iOS and macOS</strong>
  </p>
  <p>
    Browse, search, read, comment, favourite, and resume progress across phone and desktop.
  </p>
  <br />
  <p>
    <a href="README.zh-CN.md"><kbd>简体中文</kbd></a>
    <a href="TESTING.md"><kbd>Testing Guide</kbd></a>
    <a href="CLOUD_HISTORY_SYNC.md"><kbd>Cloud History Sync</kbd></a>
    <a href="bika项目文档.md"><kbd>Project Notes</kbd></a>
  </p>
  <p>
    <img src="https://img.shields.io/badge/iOS-18.0%2B-0A84FF?style=flat-square&logo=apple&logoColor=white" alt="iOS 18.0+" />
    <img src="https://img.shields.io/badge/macOS-14.0%2B-5E5CE6?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.0+" />
    <img src="https://img.shields.io/badge/SwiftUI-%40Observable-FF6B8A?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI @Observable" />
    <img src="https://img.shields.io/badge/Tests-Mock--first-2F7D5C?style=flat-square" alt="Mock-first tests" />
  </p>
</div>

---

## Releases

Current versions:

| Platform | Version | Package |
| --- | --- | --- |
| iOS | `v1.3.0` | Unsigned IPA |
| macOS | `v1.0` | DMG |

Download both platforms from [GitHub Releases](https://github.com/noasse/Bika-iOS/releases).

### iOS Installation

Download the `Bika-iOS-*-unsigned.ipa` asset from the matching iOS release. The IPA is not signed, so it must be signed with your own Apple certificate or installed with a compatible sideloading solution.

### macOS Installation

1. Download and open the macOS DMG.
2. Drag `BikaMacos.app` into `/Applications`.
3. Open the app from `/Applications`.

If Gatekeeper prevents the app from opening, first use **System Settings > Privacy & Security > Open Anyway**. For a package downloaded from this repository that you trust, you can alternatively remove its quarantine attribute:

```bash
sudo xattr -r -d com.apple.quarantine /Applications/BikaMacos.app
```

The macOS app currently uses manual updates. Download a newer DMG from GitHub Releases when a new macOS version is published.

## Why Bika

Bika is built around real reading workflows instead of isolated UI demos. It covers the full path from content discovery to long-session reading, then keeps the iOS and macOS experiences aligned where the workflows overlap.

| Reader Experience | Desktop Experience | Engineering Shape |
| --- | --- | --- |
| Category browsing, ranking, search, detail, comments, favourites, history, and progress recovery. | Native macOS sidebar navigation, compact detail panes, independent reader windows, and a singleton comments window. | SwiftUI, `@Observable`, async/await networking, injectable dependencies, shared pagination, and fixture-backed tests. |

## Highlights

| Area | What It Does |
| --- | --- |
| Discovery | Browse categories, rankings, recommendations, tags, authors, and sorted search results. Lists run on from page to page, with a side control to turn or pick pages, and reopen where you left them. Continue reading from home; recent searches are remembered. |
| Reading | Read with horizontal paging or vertical scrolling, stable image sizing and caching, persisted chapter/page position, reading on into the next chapter, and continue where you left off. |
| iPhone Duo | Adapted to the foldable: opened out on its side, lists sit beside the comic and the reader shows two pages clear of the crease; half open, the lower half becomes a console. Turning or folding keeps your place. |
| Community | Browse comments and child comments, with like and reply actions wired into the app flow. |
| Library | Manage favourites, reading history, theme mode, image quality, and content filtering settings. |
| Cloud Sync | Optionally sync history between iOS and macOS through a private self-hosted HTTPS endpoint. |
| Manga Translation (experimental) | iOS 26+: find the Japanese text on raw pages, translate it on device into Simplified Chinese or English, and show it in place. Off by default. |
| macOS | Use sidebar navigation, reader windows, waterfall reading, touchpad-friendly paging, per-page pinch zoom, and independent comments. |

## Architecture

```mermaid
flowchart LR
  API["Network\nAPI client + signing"] --> VM["ViewModels\nstate + async flow"]
  VM --> UI["SwiftUI Views\nscreens + composition"]
  Support["Support\nstorage + dependencies + mocks"] --> VM
  Support --> UI
  Shared["Shared Models\nresponses + decoding"] --> API
  Shared --> VM
  Mac["BikaMacos\ndesktop stores + windows"] --> Support
  Mac --> UI
```

### Shared Paginated Results

The category, search, author, tag, and favourites lists reuse one pagination model instead of carrying separate state machines in every screen. `ComicPager` joins the pages into one continuous list: it loads more at either end, drops comics repeated across pages, can retry a failed page, and can undo a jump. On wide screens `ComicSplitView` shows the picked comic beside the list; elsewhere it is pushed.

- [ComicPager.swift](bika/ViewModels/ComicPager.swift)
- [ComicResultsViewModel.swift](bika/ViewModels/ComicResultsViewModel.swift)
- [PaginatedComicResultsView.swift](bika/Views/Helpers/PaginatedComicResultsView.swift)
- [ComicSplitView.swift](bika/Views/Helpers/ComicSplitView.swift)

### Composed Comic Detail

The detail experience is split into focused sections, keeping metadata, episodes, recommendations, and comment navigation easier to maintain.

- [ComicDetailView.swift](bika/Views/ComicDetailView.swift)
- [ComicDetailSections.swift](bika/Views/ComicDetailSections.swift)

### Reading Continuity

The reader persists chapter and page position so users can return directly to the point where they stopped.

- [ComicReaderView.swift](bika/Views/ComicReaderView.swift)
- [ReadingProgressManager.swift](bika/Views/Helpers/ReadingProgressManager.swift)

### Optional Cloud History Sync

Cloud history sync is disabled by default and stores no server details in the repository. Users configure a private HTTPS endpoint and bearer token locally in iOS/macOS settings. Certificate SHA-256 pinning is optional for Caddy/Let's Encrypt deployments, including DuckDNS or `<VPS_PUBLIC_IP>.sslip.io` hostnames. The companion VPS service stores shared history in SQLite, keeps the newest 200 records, and exposes only the HTTPS API needed by the app.

- [CloudHistorySync.swift](bika/Support/CloudHistorySync.swift)
- [CLOUD_HISTORY_SYNC.md](CLOUD_HISTORY_SYNC.md)

### Manga Translation (Experimental)

Off by default in settings. With it on, a target language chosen and the system language pack downloaded, the reader's top-bar "翻译" switch translates the Japanese on each page and draws it over the original (the reader always opens on the original). Everything runs on device; no image leaves the phone:

1. Finding text: [comic-text-and-bubble-detector](https://huggingface.co/ogkalu/comic-text-and-bubble-detector) (Apache-2.0) boxes text inside and outside bubbles.
2. Reading it: [manga-ocr](https://huggingface.co/kha-white/manga-ocr-base) (Apache-2.0) reads vertical, multi-column and furigana text directly.
3. Translating: the system Translation framework (sessions outside a view need iOS 26), cached per page.
4. Showing: the original is painted over in the bubble's own tone and the translation set to fit, zooming with the page.

The two models (about 290 MB) are **not committed**; convert them locally before building, as described in [tools/models/README.md](tools/models/README.md). Without them recognition falls back to the rule-based + Vision path. System translation is unavailable in the simulator, so real translations can only be seen on a device.

- [MangaPageTextExtractor.swift](bika/Support/MangaTranslation/MangaPageTextExtractor.swift)
- [MangaPageTranslator.swift](bika/Support/MangaTranslation/MangaPageTranslator.swift)
- [MangaTranslationOverlayView.swift](bika/Views/Helpers/MangaTranslationOverlayView.swift)
- [Engineering design and progress (Chinese)](docs/translation/2026-10-07-manga-translation-engineering-plan.md)

### macOS Target

The macOS app lives in `BikaMacos/` and shares the existing models, networking, dependency setup, and image loading infrastructure with the iOS target. The desktop layer uses dedicated authentication, library, detail, comments, reading-history, and reader stores for split navigation, detail panes, settings, history, blocked categories, comments, and independent reader windows.

- [BikaMacosApp.swift](BikaMacos/BikaMacosApp.swift)
- [MacAuthenticationStore.swift](BikaMacos/Stores/MacAuthenticationStore.swift)
- [MacLibraryListStore.swift](BikaMacos/Stores/MacLibraryListStore.swift)
- [MacComicDetailStore.swift](BikaMacos/Stores/MacComicDetailStore.swift)
- [MacLibraryModel.swift](BikaMacos/Stores/MacLibraryModel.swift)
- [MacReaderWindowView.swift](BikaMacos/Views/MacReaderWindowView.swift)
- [MacComicDetailPane.swift](BikaMacos/Views/MacComicDetailPane.swift)

### Mock-First Dependencies

The app can switch to fixture-backed dependencies for repeatable local and CI verification.

- [AppDependencies.swift](bika/Support/AppDependencies.swift)
- [MockURLProtocol.swift](bika/Support/MockURLProtocol.swift)
- [SmokeFixtureRouter.swift](bika/Support/SmokeFixtureRouter.swift)

## Project Layout

```text
.
├── BikaMacos/              # macOS app source
├── bika/                   # Shared iOS app source
├── bikaTests/              # Unit tests
├── bikaUITests/            # UI smoke tests
├── scripts/build_and_run.sh # macOS local run/debug helper
├── scripts/test.sh         # Unified local test entry
├── TESTING.md              # Testing guide
├── CLOUD_HISTORY_SYNC.md   # Optional sync service notes
└── bika项目文档.md          # Architecture and maintenance notes
```

Inside `bika/`:

| Directory | Responsibility |
| --- | --- |
| `Models` | Response models and decoding rules. |
| `Network` | Endpoints, API client, signing, and error definitions. |
| `Support` | Dependency setup, mocks, navigation restoration, storage, and helpers. |
| `ViewModels` | Page state, pagination flow, and async business logic. |
| `Views` | Screens and feature composition. |
| `Views/Helpers` | Shared UI, reader support, pagination, and image helpers. |

## Getting Started

### Requirements

| Tool | Version or Destination |
| --- | --- |
| Xcode | `26.5`; `27.1` or later for iPhone Duo |
| iOS Simulator | `iPhone 17` |
| macOS destination | `My Mac` |

### Common Commands

```bash
chmod +x ./scripts/test.sh
./scripts/test.sh build-for-testing
./scripts/test.sh unit
./scripts/test.sh ui-smoke
./scripts/test.sh all
./scripts/build_and_run.sh --verify
```

## Testing And CI

The repository uses mock-first automated tests, so local and CI verification do not require a live backend or real account.

| Layer | Purpose |
| --- | --- |
| Unit | Validate ViewModels, support utilities, decoding, and business logic. |
| UI Smoke | Exercise core navigation and app flows with fixture-backed data. |
| CI | Run `unit` and `ui-smoke` on `push` and `pull_request`. |

More details:

- [TESTING.md](TESTING.md)
- [.github/workflows/ios-tests.yml](.github/workflows/ios-tests.yml)

## Roadmap

- Keep iOS and macOS feature surfaces aligned where user workflows overlap.
- Refine the macOS reader around trackpad, keyboard, and independent-window interactions.
- Migrate more list-style pages onto the shared paginated results pattern.
- Reduce direct singleton usage inside views.
- Expand unit coverage around ViewModels and support utilities.
- Keep critical failure paths visible instead of silently degrading user actions.

## License

No license file is currently included in this repository.
