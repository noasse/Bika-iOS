import SwiftUI
import UIKit

// MARK: - Comic Reader View

struct ComicReaderView: View {
    @State private var viewModel: ReaderViewModel
    @State private var currentPage = 0
    @State private var hasJumpedToStart = false
    @State private var pageLayout = ReaderPageLayoutStore()
    @State private var scrollAnchor = ReaderScrollAnchor()
    @State private var anchorRestoreTask: Task<Void, Never>?
    @State private var imagePrefetchTask: Task<Void, Never>?
    @State private var imagePrefetchKey: [ReaderImagePrefetchRequest]?
    /// Size of the box pages are actually rendered into, measured after safe-area expansion.
    /// Both readers lay out inside `.ignoresSafeArea()`, so this — not the safe-area-inset
    /// container — is the size images must be decoded for.
    @State private var contentSize = CGSize.zero
    /// The crease while the device is partly folded; nil whenever there is nothing to avoid.
    @State private var fold: ReaderFold?
    @State private var pagingSettings = ReaderPagingSettings()
    /// A page picked with the progress slider, for the reader on screen to scroll to.
    @State private var pageJump: PageJump?
    /// The page under the slider's thumb while it is being dragged.
    @State private var scrubbedPage: Int?
    @State private var isScrubbing = false
    @State private var toolbarMinX: CGFloat = 0
    /// Debug builds: draw what the translation pipeline recognises on each page.
    @State private var debugRecognizesText = false
    /// Read when the reader opens; changed in settings.
    @State private var translationSettings = MangaTranslationSettings()
    /// The toolbar's original/translation switch. Off whenever the reader opens: translation
    /// is something to switch on, not the way pages are shown.
    @State private var showsTranslation = false
    @State private var translationPrefetchTask: Task<Void, Never>?
#if DEBUG
    /// Progress of a chapter recognition report: pages done out of total.
    @State private var recognitionReportProgress: (done: Int, total: Int)?
    @State private var recognitionReportTask: Task<Void, Never>?
    @State private var recognitionReportItem: DiagnosticsExportItem?
    @State private var recognitionReportMessage: String?
#endif
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    private let startPageIndex: Int
    private let readingProgressManager: ReadingProgressManager
    private let imageDataLoader: any ImageDataLoading
    private let imageCache: ImageCache
    private let isUITesting: Bool

    private struct PageJump: Equatable {
        let page: Int
        let id = UUID()
    }

    /// What decides where each page of the paged reader is.
    private struct PagedGeometry: Equatable {
        let layout: ReaderSpreadLayout
        let readsRightToLeft: Bool
    }

    init(
        comicId: String,
        episodes: [Episode],
        startEpisodeIndex: Int,
        startPageIndex: Int = 0,
        readingProgressManager: ReadingProgressManager? = nil,
        imageDataLoader: any ImageDataLoading = AppDependencies.shared.imageDataLoader,
        imageCache: ImageCache = .shared,
        isUITesting: Bool = AppDependencies.shared.isUITesting
    ) {
        _viewModel = State(initialValue: ReaderViewModel(
            comicId: comicId,
            episodes: episodes,
            startEpisodeIndex: startEpisodeIndex
        ))
        self.startPageIndex = startPageIndex
        self.readingProgressManager = readingProgressManager ?? .shared
        self.imageDataLoader = imageDataLoader
        self.imageCache = imageCache
        self.isUITesting = isUITesting
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if viewModel.isLoading && viewModel.pages.isEmpty {
                ProgressView()
                    .tint(.white)
            } else if viewModel.showsFullScreenLoadError,
                      let errorMessage = viewModel.errorMessage {
                VStack(spacing: 12) {
                    Text("页面加载失败")
                        .font(.headline)
                    Text(errorMessage)
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.8))
                    Button("重试") {
                        viewModel.startLoadingPages()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.accentPink)
                }
                .padding(24)
                .foregroundStyle(.white)
            } else if viewModel.pages.isEmpty {
                Text("暂无页面")
                    .foregroundStyle(.white)
            } else {
                Group {
                    switch viewModel.readerMode {
                    case .horizontal:
                        horizontalReader

                    case .vertical:
                        verticalReader
                    }
                }
            }

            if viewModel.showsPaginationError,
               let errorMessage = viewModel.errorMessage {
                paginationErrorBanner(errorMessage)
            }

            if viewModel.showToolbar {
                toolbarOverlay
            }

#if DEBUG
            if let progress = recognitionReportProgress {
                recognitionReportBadge(progress)
            }
#endif
        }
        .background(contentGeometryProbe)
        .statusBar(hidden: !viewModel.showToolbar)
        .task {
            viewModel.startLoadingPages()
            if isUITesting {
                viewModel.showToolbar = true
            }
        }
        .onAppear {
            translationSettings = MangaTranslationSettings.load(from: AppDependencies.shared.keyValueStore)
            pagingSettings = ReaderPagingSettings.load(from: AppDependencies.shared.keyValueStore)
            // Reading a page can take longer than the auto-lock delay, without a touch.
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onChange(of: pagingSettings) { _, settings in
            settings.save(to: AppDependencies.shared.keyValueStore)
        }
        .onChange(of: showsTranslation) { _, isOn in
            if isOn {
                MangaTranslationService.shared.prepare()
                scheduleTranslationPrefetch(around: currentPage)
            } else {
                translationPrefetchTask?.cancel()
            }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            viewModel.cancelLoadingPages()
            cancelImagePrefetch()
            translationPrefetchTask?.cancel()
            saveProgress()
#if DEBUG
            recognitionReportTask?.cancel()
#endif
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                saveProgress()
            }
        }
        .onChange(of: currentPage) { _, newPage in
            scheduleImagePrefetch(around: newPage)
            scheduleTranslationPrefetch(around: newPage)
        }
        .onChange(of: viewModel.pages.count) { _, count in
            guard count > 0 else {
                cancelImagePrefetch()
                return
            }

            if !hasJumpedToStart {
                let restoredPage = min(startPageIndex, count - 1)
                hasJumpedToStart = true
                if restoredPage > 0 { goToPage(restoredPage) }
            }

            scheduleImagePrefetch(around: currentPage)
        }
        .onChange(of: viewModel.currentEpisodeIndex) { _, _ in
            pageLayout.reset()
            cancelImagePrefetch()
            translationPrefetchTask?.cancel()
        }
        .onChange(of: viewModel.readerMode) { _, _ in
            imagePrefetchKey = nil
            scheduleImagePrefetch(around: currentPage)
        }
#if DEBUG
        .sheet(item: $recognitionReportItem) { item in
            ActivityShareSheet(fileURL: item.url)
        }
        .alert(
            "识别报告",
            isPresented: Binding(
                get: { recognitionReportMessage != nil },
                set: { if !$0 { recognitionReportMessage = nil } }
            )
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(recognitionReportMessage ?? "")
        }
#endif
    }

    /// `scrollPosition(id:)` reports `nil` whenever the scroll view is between items. Dropping
    /// those keeps `currentPage` — the one place the reader records where the reader is — always
    /// answerable, which is what progress saving and the page counter need.
    ///
    /// - Parameter layout: the paged reader's spreads. A spread is one position, wherever in it
    ///   the reader's page is: unfolding on page 4 and folding again must not move to page 3.
    private func scrollPositionBinding(in layout: ReaderSpreadLayout? = nil) -> Binding<Int?> {
        Binding(
            get: { layout?.spread(containing: currentPage).lowerBound ?? currentPage },
            set: { newPosition in
                // While a resize is settling the scroll view reports whatever page the old
                // offset happens to fall on; saving that would lose the reader's place.
                guard let newPosition, !scrollAnchor.isRestoring else { return }
                guard let layout else {
                    currentPage = newPosition
                    return
                }
                let spread = layout.spread(containing: newPosition)
                if !spread.contains(currentPage) { currentPage = spread.lowerBound }
            }
        )
    }

    /// Moves to a page the reader asked for, rather than one they scrolled to.
    private func goToPage(_ page: Int) {
        guard viewModel.pages.indices.contains(page) else { return }
        currentPage = page
        pageJump = PageJump(page: page)
    }

    /// Measures the same `.ignoresSafeArea()` box the two readers lay out in, so the decode
    /// target the prefetcher uses is the one the visible page will ask for.
    private var contentGeometryProbe: some View {
        // `ignoresSafeArea` goes last: outside it, geometry is still that of the safe area.
        Color.clear
            .onGeometryChange(for: CGSize.self) { geometry in
                geometry.size
            } action: { _, newSize in
                guard ReaderViewportUpdate.shouldApply(
                    currentSize: contentSize,
                    newSize: newSize
                ) else {
                    return
                }
                contentSize = newSize
                imagePrefetchKey = nil
                scheduleImagePrefetch(around: currentPage)
            }
            .onGeometryChange(for: ReaderFold?.self) { geometry in
                ReaderFold(in: geometry)
            } action: { newFold in
                withAnimation(.easeInOut(duration: 0.25)) { fold = newFold }
            }
            .ignoresSafeArea()
    }

    /// The one decode target every page in the reader is loaded at, whether it is being
    /// prefetched or displayed.
    private func readerDecodeTarget() -> ImageDecodeTarget? {
        ReaderDecodeTargetResolver.target(
            mode: viewModel.readerMode,
            contentSize: contentSize
        )
    }

    private func paginationErrorBanner(_ errorMessage: String) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)

                VStack(alignment: .leading, spacing: 2) {
                    Text("后续页面加载失败")
                        .font(.subheadline.weight(.semibold))
                    Text(errorMessage)
                        .font(.caption)
                        .lineLimit(2)
                        .foregroundStyle(.white.opacity(0.8))
                }

                Spacer(minLength: 8)

                Button("重试") {
                    viewModel.startLoadingPages()
                }
                .buttonStyle(.bordered)
                .tint(.white)
                .accessibilityIdentifier("reader.paginationRetry")
            }
            .padding(12)
            .foregroundStyle(.white)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .accessibilityIdentifier("reader.paginationError")
        }
        .padding(.horizontal, 16)
        .padding(.bottom, viewModel.showToolbar ? 124 : 16)
    }

    // MARK: - Tap to Toggle Toolbar

    private func handleTap(_ location: CGPoint) {
        // No usable width yet means no meaningful centre band. Bail out instead of clamping to
        // 1pt, which used to silently produce a tap zone nothing could ever hit.
        guard contentSize.width.isFinite, contentSize.width > 0 else { return }
        let screenWidth = contentSize.width
        let center = screenWidth / 2
        let margin = screenWidth * 0.3
        if location.x > center - margin && location.x < center + margin {
            withAnimation(.easeInOut(duration: 0.2)) {
                viewModel.toggleToolbar()
            }
        }
    }

    // MARK: - Horizontal Reader

    private var canShowTwoPages: Bool {
        ReaderSpreadLayout.canShowTwoPages(in: contentSize)
    }

    private var spreadLayout: ReaderSpreadLayout {
        ReaderSpreadLayout(
            pageCount: viewModel.pages.count,
            isDouble: pagingSettings.showsTwoPages && canShowTwoPages,
            firstPageAlone: pagingSettings.firstPageAlone,
            standsAlone: { ReaderSpreadLayout.standsAlone(aspectRatio: aspectRatio(of: $0)) }
        )
    }

    private func aspectRatio(of index: Int) -> CGFloat? {
        readerPageID(for: index).flatMap { pageLayout.aspectRatios[$0] }
    }

    /// Every page is its own item, half as wide as the reader when it shares the screen, so a
    /// spread always adds up to one screen and paging needs no special casing. It also keeps each
    /// page's view, and the image in it, when the device folds and pairs come apart.
    ///
    /// Not a lazy stack: that estimates the width of pages it has not made, and with full and
    /// half screens mixed the estimate is off, which moves every page when they run from the
    /// right. All pages take their place here, but only those near the reader load anything.
    private var horizontalReader: some View {
        let layout = spreadLayout
        let shown = layout.spread(containing: currentPage)
        let loaded = (shown.lowerBound - 3)..<(shown.upperBound + 3)
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(viewModel.pages.enumerated()), id: \.offset) { index, page in
                        let spread = layout.spread(containing: index)
                        Group {
                            if loaded.contains(index) {
                                pagedPage(index, page: page, spread: spread, isDouble: layout.isDouble)
                            } else {
                                Color.clear
                            }
                        }
                        .containerRelativeFrame(.horizontal) { length, _ in
                            spread.count == 2 ? length / 2 : length
                        }
                        // The page view's own backdrop, also behind the room left for a crease.
                        .background(Color(white: 0.1))
                        .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: scrollPositionBinding(in: layout))
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.never)
            .onAppear {
                // On iPhone Duo's inner display the initial `scrollPosition` is not applied to a
                // new paged scroll view: it opens on page 1 while the counter keeps the real page.
                settlePagedReader(using: proxy, layout: layout)
            }
            .onScrollGeometryChange(for: CGSize.self) { geometry in
                geometry.containerSize
            } action: { _, _ in
                // The scroll view's own size, not the reader's: while the device folds, the
                // scroll view gets there later, and a position set before that is lost.
                settlePagedReader(using: proxy, layout: spreadLayout)
            }
            .onChange(of: PagedGeometry(
                layout: layout,
                readsRightToLeft: pagingSettings.readsRightToLeft
            )) { old, new in
                // Pages pairing up differently further on, as their sizes become known, leave
                // the current spread where it is.
                let isSamePlace = old.readsRightToLeft == new.readsRightToLeft
                    && old.layout.spreadIndex(containing: currentPage) == new.layout.spreadIndex(containing: currentPage)
                    && old.layout.spread(containing: currentPage) == new.layout.spread(containing: currentPage)
                if !isSamePlace { settlePagedReader(using: proxy, layout: new.layout) }
            }
            .onChange(of: pageJump) { _, _ in
                settlePagedReader(using: proxy, layout: layout)
            }
        }
        .environment(\.layoutDirection, pagingSettings.readsRightToLeft ? .rightToLeft : .leftToRight)
        .ignoresSafeArea()
        .onDisappear {
            anchorRestoreTask?.cancel()
            scrollAnchor.endRestoring()
        }
    }

    private func pagedPage(_ index: Int, page: ComicPage, spread: Range<Int>, isDouble: Bool) -> some View {
        let pageID = readerPageID(for: index)
        let insets = ReaderFold.insets(
            for: index,
            in: spread,
            isDouble: isDouble,
            isWide: ReaderSpreadLayout.isWide(aspectRatio: aspectRatio(of: index)),
            fold: fold,
            viewportSize: contentSize
        )
        return ZoomableImageView(
            url: page.media.imageURL,
            imageLoader: imageDataLoader,
            imageCache: imageCache,
            decodeTarget: readerDecodeTarget(),
            pageID: pageID,
            fitsWholePage: true,
            horizontalPlacement: placement(of: index, in: spread),
            onImageAspectRatio: { aspectRatio in
                guard let pageID else { return }
                pageLayout.record(aspectRatio, for: pageID)
            },
            onSingleTap: handleTap,
            debugRecognizesText: debugRecognizesText,
            translationTarget: shownTranslationTarget
        )
        .accessibilityIdentifier("reader.page.\(index + 1)")
        .padding(.leading, insets.leading)
        .padding(.trailing, insets.trailing)
        .padding(.bottom, insets.bottom)
    }

    /// Facing pages meet at the spine; a page alone is centred.
    private func placement(of page: Int, in spread: Range<Int>) -> ZoomingImageScrollView.HorizontalPlacement {
        guard spread.count == 2 else { return .center }
        let isOnTheLeft = (page == spread.lowerBound) != pagingSettings.readsRightToLeft
        return isOnTheLeft ? .right : .left
    }

    /// Puts the current spread on screen after something moved it: a resize, a change of
    /// pairing, or a page picked with the slider.
    private func settlePagedReader(using proxy: ScrollViewProxy, layout: ReaderSpreadLayout) {
        scrollAnchor.beginRestoring()
        anchorRestoreTask?.cancel()
        let target = layout.spread(containing: currentPage).lowerBound
        // Follows the layout direction by itself: the right edge when pages run from the right.
        let anchor = UnitPoint.leading
        proxy.scrollTo(target, anchor: anchor)
        anchorRestoreTask = Task {
            for _ in 0..<2 {
                guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
                proxy.scrollTo(target, anchor: anchor)
            }
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
            scrollAnchor.endRestoring()
        }
    }

    // MARK: - Vertical Reader

    private var verticalReader: some View {
        GeometryReader { geometry in
            let viewportWidth = max(geometry.size.width, 1)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(viewModel.pages.enumerated()), id: \.offset) { index, page in
                            let pageID = readerPageID(for: index)
                            ZoomableImageView(
                                url: page.media.imageURL,
                                imageLoader: imageDataLoader,
                                imageCache: imageCache,
                                decodeTarget: readerDecodeTarget(),
                                pageID: pageID,
                                onImageAspectRatio: { aspectRatio in
                                    guard let pageID else { return }
                                    pageLayout.record(aspectRatio, for: pageID)
                                },
                                onSingleTap: handleTap,
                                debugRecognizesText: debugRecognizesText,
                                translationTarget: shownTranslationTarget
                            )
                            .onAppear {
                                guard let pageID else { return }
                                pageLayout.registerSample(pageID)
                            }
                            .frame(
                                width: viewportWidth,
                                height: pageHeight(for: index, viewportWidth: viewportWidth)
                            )
                            .onGeometryChange(for: CGRect.self) { row in
                                row.frame(in: .scrollView)
                            } action: { frame in
                                scrollAnchor.record(pageIndex: index, frame: frame)
                            }
                            .id(index)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollPosition(id: scrollPositionBinding())
                .scrollIndicators(.automatic)
                .onChange(of: viewportWidth, initial: true) { oldWidth, newWidth in
                    if oldWidth == newWidth {
                        scrollAnchor.start(viewportWidth: newWidth)
                    } else {
                        restoreScrollAnchor(using: proxy, viewportSize: geometry.size)
                    }
                }
                .onChange(of: pageJump) { _, jump in
                    guard let jump else { return }
                    scrollAnchor.moveToTop(ofPage: jump.page)
                    restoreScrollAnchor(using: proxy, viewportSize: geometry.size)
                }
            }
        }
        .ignoresSafeArea()
        .onDisappear {
            anchorRestoreTask?.cancel()
            scrollAnchor.endRestoring()
        }
    }

    /// Puts the reader back where it was once the pages have been laid out at a new width.
    private func restoreScrollAnchor(using proxy: ScrollViewProxy, viewportSize: CGSize) {
        scrollAnchor.beginRestoring()
        anchorRestoreTask?.cancel()
        let index = scrollAnchor.pageIndex
        let anchor = ReaderScrollAnchor.scrollAnchor(
            fraction: scrollAnchor.fraction,
            pageHeight: pageHeight(for: index, viewportWidth: viewportSize.width),
            viewportHeight: viewportSize.height
        )
        anchorRestoreTask = Task {
            // The first pass moves there; the rows above are then real rather than estimated,
            // which can shift the page, so a second pass settles it.
            for _ in 0..<2 {
                guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
                proxy.scrollTo(index, anchor: anchor)
            }
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
            scrollAnchor.start(viewportWidth: viewportSize.width)
        }
    }

    private func pageHeight(for index: Int, viewportWidth: CGFloat) -> CGFloat {
        pageLayout.pageHeight(
            for: readerPageID(for: index),
            viewportWidth: viewportWidth
        )
    }

    private func readerPageID(for index: Int) -> ReaderPageID? {
        guard viewModel.pages.indices.contains(index),
              let episodeID = viewModel.currentEpisode?.id,
              let imageURL = viewModel.pages[index].media.imageURL else {
            return nil
        }

        let page = viewModel.pages[index]
        let backendID = page.id?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ReaderPageID(
            episodeID: episodeID,
            backendPageID: backendID.flatMap { $0.isEmpty ? nil : $0 },
            imageURL: imageURL
        )
    }

    // MARK: - Translation

    /// The language pages can be translated into; nil when translation is off in settings,
    /// no language is chosen, or the system cannot translate outside a view (before iOS 26).
    private var translationTarget: MangaTranslationLanguage? {
        AppleTranslationEngine.isAvailableOnThisSystem ? translationSettings.activeTarget : nil
    }

    /// The language pages are translated into right now: only with the reader's switch on.
    private var shownTranslationTarget: MangaTranslationLanguage? {
        showsTranslation ? translationTarget : nil
    }

    /// Translates the two pages after those on screen, ahead of the reader, so they are ready on arrival. Their
    /// recognition waits behind any page on screen; scrolling on cancels what is left.
    private func scheduleTranslationPrefetch(around index: Int) {
        translationPrefetchTask?.cancel()
        guard let language = shownTranslationTarget, let decodeTarget = readerDecodeTarget() else { return }
        let lastShown = viewModel.readerMode == .horizontal
            ? spreadLayout.spread(containing: index).upperBound - 1
            : index
        let urls = [lastShown + 1, lastShown + 2]
            .filter { viewModel.pages.indices.contains($0) }
            .compactMap { viewModel.pages[$0].media.imageURL }
        guard !urls.isEmpty else { return }
        let loader = imageDataLoader
        let cache = imageCache
        translationPrefetchTask = Task(priority: .utility) {
            let translator = await MangaTranslationService.shared.translator()
            for url in urls {
                guard !Task.isCancelled else { return }
                // Failures are left to the page itself, which retries and shows them.
                _ = try? await translator.translate(pageURL: url, image: {
                    let asset = try await cache.loadAsset(
                        for: url, target: decodeTarget, overscan: 2, priority: .utility, imageLoader: loader,
                        diagnosticContext: ImageDiagnosticContext(purpose: .readerPrefetch, url: url)
                    )
                    guard let image = asset.image.cgImage else { throw CocoaError(.fileReadCorruptFile) }
                    return image
                }, to: language, urgency: .prefetch)
            }
        }
    }

    // MARK: - Image Prefetch

    private func scheduleImagePrefetch(around index: Int) {
        let pageCount = viewModel.pages.count
        guard pageCount > 0 else {
            cancelImagePrefetch()
            return
        }

        let clampedIndex = min(max(index, 0), pageCount - 1)
        let requests = ReaderImagePrefetchPlan.indices(
            currentIndex: clampedIndex,
            pageCount: pageCount,
            lookBehind: 1,
            lookAhead: 4
        )
        .compactMap(imagePrefetchRequest)

        let nextKey = requests
        guard nextKey != imagePrefetchKey else { return }
        imagePrefetchKey = nextKey

        imagePrefetchTask?.cancel()
        guard !requests.isEmpty else { return }

        let imageLoader = imageDataLoader
        let imageCache = imageCache
        let prefetchKey = nextKey
        imagePrefetchTask = Task(priority: .utility) {
            let prefetchedAspectRatios = await ReaderImagePrefetcher.prefetch(
                requests: requests,
                imageLoader: imageLoader,
                imageCache: imageCache
            )
            guard !Task.isCancelled, imagePrefetchKey == prefetchKey else { return }
            pageLayout.record(prefetchedAspectRatios)
        }
    }

    private func cancelImagePrefetch() {
        imagePrefetchTask?.cancel()
        imagePrefetchTask = nil
        imagePrefetchKey = nil
    }

    private func imagePrefetchRequest(for index: Int) -> ReaderImagePrefetchRequest? {
        guard viewModel.pages.indices.contains(index),
              let url = viewModel.pages[index].media.imageURL,
              let pageID = readerPageID(for: index) else {
            return nil
        }

        guard let target = readerDecodeTarget() else { return nil }
        return ReaderImagePrefetchRequest(
            pageID: pageID,
            url: url,
            target: target,
            diagnosticContext: ImageDiagnosticContext(
                purpose: .readerPrefetch,
                url: url,
                pageStableID: pageID.backendPageID ?? pageID.imageURL.absoluteString
            )
        )
    }

    // MARK: - Save Progress

    private func saveProgress() {
        guard let episode = viewModel.currentEpisode else { return }
        readingProgressManager.save(
            comicId: viewModel.comicId,
            progress: .init(
                episodeOrder: episode.order,
                episodeTitle: episode.title,
                pageIndex: currentPage
            )
        )
    }

    // MARK: - Toolbar

    private var toolbarOverlay: some View {
        VStack(spacing: 0) {
            // 顶部栏：背景延伸到顶部和两侧安全区（折叠屏的状态栏在侧边）
            HStack {
                Button {
                    saveProgress()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.title3)
                }
                .accessibilityIdentifier("reader.close")

                // Leading rather than centred, where an open fold would run through it.
                Text(viewModel.currentEpisode?.title ?? "")
                    .font(.subheadline)
                    .lineLimit(1)
                    .padding(.leading, 8)
                    .frame(maxWidth: verticalFold.map { max($0.frame.minX - toolbarMinX - 72, 0) }, alignment: .leading)

                Spacer()

                if translationTarget != nil {
                    Button {
                        showsTranslation.toggle()
                    } label: {
                        Text(showsTranslation ? "译文" : "翻译")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(showsTranslation ? Color.accentPink : Color.gray.opacity(0.5)))
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel(showsTranslation ? "显示原文" : "翻译本页")
                    .accessibilityIdentifier("reader.translationToggle")
                }

#if DEBUG
                Menu {
                    Toggle("显示识别框", isOn: $debugRecognizesText)
                        .onChange(of: debugRecognizesText) { _, isOn in
                            if isOn { MangaPageTextExtractor.preloadModels() }
                        }
                    Button("识别并导出本章") {
                        startRecognitionReport()
                    }
                    .disabled(recognitionReportTask != nil)
                } label: {
                    Image(systemName: debugRecognizesText ? "text.viewfinder" : "viewfinder")
                        .font(.subheadline)
                }
                .accessibilityLabel("文字识别调试")
                .accessibilityIdentifier("reader.debugTextRecognition")
#endif

                if viewModel.readerMode == .horizontal {
                    pagingMenu
                }
            }
            .padding()
            .background(
                Rectangle()
                    .fill(.regularMaterial)
                    .ignoresSafeArea(edges: [.top, .horizontal])
            )

            Spacer()

            // 底部栏：背景延伸到底部和两侧安全区
            bottomControls
            .font(.subheadline)
            .padding()
            .background(
                Rectangle()
                    .fill(.regularMaterial)
                    .ignoresSafeArea(edges: [.bottom, .horizontal])
            )
        }
        .foregroundStyle(.white)
        // White controls need the dark material whichever theme the app is in.
        .environment(\.colorScheme, .dark)
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.frame(in: .global).minX
        } action: { minX in
            toolbarMinX = minX
        }
    }

    private var verticalFold: ReaderFold? {
        fold.flatMap { $0.isVertical ? $0 : nil }
    }

    /// Held like a book, the two rows sit either side of the crease instead of across it.
    @ViewBuilder
    private var bottomControls: some View {
        if let verticalFold {
            HStack(spacing: 0) {
                progressRow
                    .padding(.trailing, 16)
                    .frame(width: max(verticalFold.frame.minX - toolbarMinX - 16, 0))
                Color.clear
                    .frame(width: verticalFold.frame.width, height: 1)
                chapterRow
                    .padding(.leading, 16)
            }
        } else {
            VStack(spacing: 14) {
                progressRow
                chapterRow
            }
        }
    }

    private var chapterRow: some View {
        HStack(spacing: 20) {
            Button {
                currentPage = 0
                viewModel.previousEpisode()
            } label: {
                Image(systemName: "chevron.left")
                Text("上一章")
            }
            .disabled(!viewModel.hasPreviousEpisode || viewModel.isLoading)
            .accessibilityIdentifier("reader.previousEpisode")

            Spacer()

            Button {
                let newMode: ReaderViewModel.ReaderMode = viewModel.readerMode == .horizontal ? .vertical : .horizontal
                viewModel.setReaderMode(newMode)
            } label: {
                Image(systemName: viewModel.readerMode == .horizontal ? "arrow.up.arrow.down" : "arrow.left.arrow.right")
                Text(viewModel.readerMode == .horizontal ? "滚动" : "翻页")
            }
            .accessibilityIdentifier("reader.toggleMode")

            Spacer()

            Button {
                currentPage = 0
                viewModel.nextEpisode()
            } label: {
                Text("下一章")
                Image(systemName: "chevron.right")
            }
            .disabled(!viewModel.hasNextEpisode || viewModel.isLoading)
            .accessibilityIdentifier("reader.nextEpisode")
        }
    }

    // MARK: - Progress

    private var readsRightToLeft: Bool {
        viewModel.readerMode == .horizontal && pagingSettings.readsRightToLeft
    }

    /// Where the reader is in the chapter, and a way to get anywhere else in it. Runs the way
    /// the pages do.
    private var progressRow: some View {
        HStack(spacing: 12) {
            Text(pageCounter(for: scrubbedPage ?? currentPage))
                .font(.caption.monospacedDigit())
                .fixedSize()
                .environment(\.layoutDirection, .leftToRight)

            if viewModel.pages.count > 1 {
                Slider(value: scrubberValue, in: 0...Double(viewModel.pages.count - 1)) { isEditing in
                    isScrubbing = isEditing
                    // Loading every page the thumb passes would leave the one it stops on waiting.
                    if !isEditing, let page = scrubbedPage {
                        scrubbedPage = nil
                        goToPage(page)
                    }
                }
                .tint(Color.accentPink)
                .accessibilityLabel("阅读进度")
                .accessibilityValue("第 \(currentPage + 1) 页，共 \(viewModel.pages.count) 页")
                .accessibilityIdentifier("reader.progress")
            } else {
                Spacer()
            }
        }
        .environment(\.layoutDirection, readsRightToLeft ? .rightToLeft : .leftToRight)
    }

    private var scrubberValue: Binding<Double> {
        Binding(
            get: { Double(scrubbedPage ?? currentPage) },
            set: { value in
                let page = Int(value.rounded())
                if isScrubbing {
                    scrubbedPage = page
                } else if page != currentPage {
                    // VoiceOver's adjustments come without an editing session.
                    goToPage(page)
                }
            }
        )
    }

    private func pageCounter(for page: Int) -> String {
        let count = viewModel.pages.count
        guard viewModel.readerMode == .horizontal else { return "\(page + 1)/\(count)" }
        let spread = spreadLayout.spread(containing: page)
        return spread.count == 2
            ? "\(spread.lowerBound + 1)–\(spread.upperBound)/\(count)"
            : "\(page + 1)/\(count)"
    }

    private var pagingMenu: some View {
        Menu {
            Toggle("从右往左翻页", isOn: $pagingSettings.readsRightToLeft)
            if canShowTwoPages {
                Toggle("双页显示", isOn: $pagingSettings.showsTwoPages)
                Toggle("封面单独一页", isOn: $pagingSettings.firstPageAlone)
                    .disabled(!pagingSettings.showsTwoPages)
            }
        } label: {
            Image(systemName: "book")
                .font(.subheadline)
        }
        .accessibilityLabel("翻页设置")
        .accessibilityIdentifier("reader.pagingMenu")
    }
}

#if DEBUG
// MARK: - Recognition report (debug)

extension ComicReaderView {
    private func recognitionReportBadge(_ progress: (done: Int, total: Int)) -> some View {
        VStack {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(.white)
                Text("识别本章 \(progress.done)/\(progress.total)")
                    .font(.subheadline.monospacedDigit())
                Button("取消") {
                    recognitionReportTask?.cancel()
                }
                .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.top, viewModel.showToolbar ? 64 : 12)
            Spacer()
        }
    }

    /// Recognises every page of the current chapter, one at a time through the same queue as
    /// the overlay, and offers the result as a JSON file. A page that fails is recorded and the
    /// run continues; cancelling, or leaving the reader, stops it without exporting.
    private func startRecognitionReport() {
        guard recognitionReportTask == nil else { return }
        MangaPageTextExtractor.preloadModels()
        guard let episode = viewModel.currentEpisode,
              !viewModel.pages.isEmpty,
              let target = readerDecodeTarget() else {
            recognitionReportMessage = "页面尚未加载完成，请稍后再试。"
            return
        }

        let urls = viewModel.pages.map(\.media.imageURL)
        let loader = imageDataLoader
        let cache = imageCache
        let comicID = viewModel.comicId
        // With translation switched on and a language chosen, the report carries translations.
        let translationTarget = MangaTranslationSettings.load(from: AppDependencies.shared.keyValueStore).activeTarget
        let translationEngine: any MangaTranslationEngine = AppleTranslationEngine()
        recognitionReportProgress = (0, urls.count)

        recognitionReportTask = Task {
            defer {
                recognitionReportTask = nil
                recognitionReportProgress = nil
            }
            var pages: [MangaRecognitionReport.Page] = []
            for (index, url) in urls.enumerated() {
                guard !Task.isCancelled else { return }
                pages.append(await Self.recognisePage(
                    index: index, url: url, target: target, loader: loader, cache: cache,
                    translateTo: translationTarget, engine: translationEngine
                ))
                recognitionReportProgress = (index + 1, urls.count)
            }
            guard !Task.isCancelled else { return }

            let report = MangaRecognitionReport(
                textRecognizer: MangaPageTextExtractor().recognizerIdentifier,
                recognizerLoadMilliseconds: MangaOCRRecognizer.bundled?.loadMilliseconds,
                recognizerLoadFailure: MangaOCRRecognizer.loadFailure,
                textDetector: MangaPageTextExtractor().detectorIdentifier,
                detectorLoadMilliseconds: ComicTextDetector.bundled?.loadMilliseconds,
                detectorLoadFailure: ComicTextDetector.loadFailure,
                translationTarget: translationTarget?.rawValue,
                translationEngine: translationTarget.map { _ in translationEngine.identifier },
                appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?",
                buildNumber: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?",
                deviceModel: Self.deviceModelIdentifier(),
                systemVersion: UIDevice.current.systemVersion,
                comicID: comicID,
                episodeOrder: episode.order,
                episodeTitle: episode.title,
                pages: pages
            )
            do {
                recognitionReportItem = DiagnosticsExportItem(url: try report.write())
            } catch {
                recognitionReportMessage = "写入报告失败：\(error.localizedDescription)"
            }
        }
    }

    private static func recognisePage(
        index: Int,
        url: URL?,
        target: ImageDecodeTarget,
        loader: any ImageDataLoading,
        cache: ImageCache,
        translateTo translationTarget: MangaTranslationLanguage?,
        engine: any MangaTranslationEngine
    ) async -> MangaRecognitionReport.Page {
        func failed(_ message: String) -> MangaRecognitionReport.Page {
            .init(index: index, pixelWidth: nil, pixelHeight: nil, milliseconds: nil, error: message, blocks: [])
        }
        guard let url else { return failed("页面没有图片地址") }
        do {
            // Same decode target and cache as the reader, so pages already on screen are not
            // downloaded or decoded again.
            let asset = try await cache.loadAsset(
                for: url,
                target: target,
                overscan: 2,
                priority: .utility,
                imageLoader: loader,
                diagnosticContext: ImageDiagnosticContext(purpose: .readerPrefetch, url: url)
            )
            guard let cgImage = asset.image.cgImage else { return failed("图片无法解码") }
            let result = try await MangaTextRecognitionQueue.shared.run {
                try MangaPageTextExtractor().timedExtract(from: cgImage)
            }
            var page = MangaRecognitionReport.Page(
                index: index,
                pixelWidth: cgImage.width,
                pixelHeight: cgImage.height,
                milliseconds: result.milliseconds,
                error: nil,
                blocks: result.blocks,
                stages: result.stages
            )
            if let translationTarget, !result.blocks.isEmpty {
                // Straight to the engine, not through the cache: the report measures it.
                let clock = ContinuousClock()
                let start = clock.now
                do {
                    page.translations = try await engine.translate(result.blocks.map(\.sourceText), to: translationTarget)
                    page.translationMilliseconds = Int(start.duration(to: clock.now) / .milliseconds(1))
                } catch {
                    page.translationError = error.localizedDescription
                }
            }
            return page
        } catch is CancellationError {
            return failed("已取消")
        } catch {
            return failed(error.localizedDescription)
        }
    }

    /// The hardware identifier, e.g. iPhone17,1 — more useful than "iPhone" when comparing runs.
    private static func deviceModelIdentifier() -> String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
#endif

nonisolated enum ReaderImagePrefetchPlan {
    static func indices(
        currentIndex: Int,
        pageCount: Int,
        lookBehind: Int,
        lookAhead: Int
    ) -> [Int] {
        guard pageCount > 0 else { return [] }

        let current = min(max(currentIndex, 0), pageCount - 1)
        let forwardEnd = min(pageCount - 1, current + max(lookAhead, 0))
        var indices: [Int] = []
        if current < forwardEnd {
            indices.append(contentsOf: (current + 1)...forwardEnd)
        }

        let backwardEnd = max(0, current - max(lookBehind, 0))
        if backwardEnd < current {
            indices.append(contentsOf: stride(from: current - 1, through: backwardEnd, by: -1))
        }

        return indices
    }
}

nonisolated struct ReaderImagePrefetchRequest: Equatable, Sendable {
    let pageID: ReaderPageID
    let url: URL
    let target: ImageDecodeTarget
    let diagnosticContext: ImageDiagnosticContext

    static func == (
        lhs: ReaderImagePrefetchRequest,
        rhs: ReaderImagePrefetchRequest
    ) -> Bool {
        lhs.pageID == rhs.pageID
            && lhs.url == rhs.url
            && lhs.target == rhs.target
    }
}

nonisolated private struct ReaderImagePrefetchResult: Sendable {
    let pageID: ReaderPageID
    let layoutAspectRatio: CGFloat
}

nonisolated enum ReaderImagePrefetcher {
    private static let maximumConcurrentRequests = 2

    static func prefetch(
        requests: [ReaderImagePrefetchRequest],
        imageLoader: any ImageDataLoading,
        imageCache: ImageCache
    ) async -> [ReaderPageID: CGFloat] {
        guard !requests.isEmpty else { return [:] }

        var nextIndex = 0
        var layoutAspectRatios: [ReaderPageID: CGFloat] = [:]
        await withTaskGroup(of: ReaderImagePrefetchResult?.self) { group in
            let initialRequestCount = min(maximumConcurrentRequests, requests.count)
            for _ in 0..<initialRequestCount {
                let request = requests[nextIndex]
                nextIndex += 1
                group.addTask {
                    await prefetch(request: request, imageLoader: imageLoader, imageCache: imageCache)
                }
            }

            while let result = await group.next() {
                if let result {
                    layoutAspectRatios[result.pageID] = result.layoutAspectRatio
                }

                if Task.isCancelled {
                    group.cancelAll()
                    return
                }

                guard nextIndex < requests.count else { continue }
                let request = requests[nextIndex]
                nextIndex += 1
                group.addTask {
                    await prefetch(request: request, imageLoader: imageLoader, imageCache: imageCache)
                }
            }
        }
        return layoutAspectRatios
    }

    private static func prefetch(
        request: ReaderImagePrefetchRequest,
        imageLoader: any ImageDataLoading,
        imageCache: ImageCache
    ) async -> ReaderImagePrefetchResult? {
        guard !Task.isCancelled else { return nil }

        do {
            let asset = try await imageCache.loadAsset(
                for: request.url,
                target: request.target,
                overscan: 2,
                priority: .utility,
                imageLoader: imageLoader,
                diagnosticContext: request.diagnosticContext
            )
            guard !Task.isCancelled else { return nil }
            return ReaderImagePrefetchResult(
                pageID: request.pageID,
                layoutAspectRatio: asset.layoutAspectRatio
            )
        } catch {
            // Prefetch failures should never block reading; the visible page loader still handles retries.
            return nil
        }
    }
}
