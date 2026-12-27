import SwiftUI
import UIKit

// MARK: - Comic Reader View

struct ComicReaderView: View {
    @State private var viewModel: ReaderViewModel
    @State private var currentPage = 0
    /// The page named while scrolling. `currentPage`, the one at the top, is where reading
    /// resumes.
    @State private var mostVisiblePage = 0
    @State private var hasJumpedToStart = false
    @State private var pageLayout = ReaderPageLayoutStore()
    @State private var scrollAnchor = ReaderScrollAnchor()
    @State private var anchorRestoreTask: Task<Void, Never>?
    /// The paged reader's counterpart. Separate, because switching modes shows the new reader
    /// before the old one goes and cleans up.
    @State private var pagedSettleTask: Task<Void, Never>?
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
    @State private var scrubber = ReaderScrubber()
    @State private var indicatorDrag = ReaderScrollIndicatorDrag()
    /// Past the last page, on the card leading to the next chapter. `currentPage` stays on the
    /// last page meanwhile.
    @State private var isAtChapterEnd = false
    /// Where a page turn in progress is headed, so that a quick second tap adds to it.
    @State private var turnTarget: (position: Int, expires: Date)?
    @State private var isScrubbing = false
    /// While the slider is dragged: the pages shown in full. The rest are previews until the
    /// finger rests or lets go.
    @State private var scrubFullPages: Range<Int>?
    @State private var scrubRestTask: Task<Void, Never>?
    @State private var toolbarMinX: CGFloat = 0
    /// How wide a column the status bar takes down the trailing edge, as on an unfolded iPhone
    /// Duo on its side. Zero anywhere else, a notch held sideways included: that insets both
    /// edges alike.
    @State private var statusColumnWidth: CGFloat = 0
    /// Set while the top row can share a line with the status bar.
    @State private var topRowPlacement: ReaderTopRowPlacement?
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

    private struct PagedScroll: Equatable {
        let containerSize: CGSize
        let contentWidth: CGFloat
        /// The screen nearest to where the scroll view is, counted in reading order.
        let screen: Int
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

            if let consoleHeight {
                foldConsole
                    .frame(height: consoleHeight)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .ignoresSafeArea()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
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
            scrubber.cancel()
            scrubRestTask?.cancel()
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
            guard !isScrubbing else { return scrubDidReach(newPage) }
            finishEpisodeIfOnLastPage()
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
            finishEpisodeIfOnLastPage()
        }
        .onChange(of: viewModel.currentEpisodeIndex) { _, _ in
            endScrubbing()
            isAtChapterEnd = false
            turnTarget = nil
            mostVisiblePage = 0
            // Loaded at once, the new pages take the place of the old ones without the reader
            // opening again.
            goToPage(0)
            pageLayout.reset()
            cancelImagePrefetch()
            translationPrefetchTask?.cancel()
        }
        .onChange(of: viewModel.readerMode) { _, _ in
            endScrubbing()
            isAtChapterEnd = false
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

    /// The paged reader came to rest on, or is passing, a screen.
    ///
    /// Read off the scroll view rather than bound with `scrollPosition(id:)`, which does not
    /// report scrolling done in code, such as following the slider, and scrolls back when
    /// `currentPage` is set for it.
    private func pagedReaderDidMove(toScreen screen: Int, in layout: ReaderSpreadLayout) {
        let isEnd = screen >= layout.spreads.count
        if isAtChapterEnd != isEnd { isAtChapterEnd = isEnd }
        guard !isEnd else {
            currentPage = max(viewModel.pages.count - 1, 0)
            return
        }
        // A spread is one position, wherever in it the reader's page is: unfolding on page 4
        // and folding again must not move to page 3.
        let spread = layout.spreads[max(screen, 0)]
        if !spread.contains(currentPage) { currentPage = spread.lowerBound }
    }

    /// Whether the pages are moving because someone is reading. Positions reported otherwise come
    /// from a resize being worked out, over several frames of a rotation or a fold; taking one
    /// for a page turn would lose the reader's place. So would the last chapter's pages, still
    /// bouncing back from the pull that opened this one.
    private var isMovedByReader: Bool {
        guard !viewModel.pages.isEmpty else { return false }
        return scrubber.isScrolling || scrubber.isActive || turnTarget.map { $0.expires > .now } ?? false
    }

    /// Moves to a page the reader asked for, rather than one they scrolled to.
    private func goToPage(_ page: Int) {
        guard viewModel.pages.indices.contains(page) else { return }
        isAtChapterEnd = false
        turnTarget = nil
        currentPage = page
        pageJump = PageJump(page: page)
    }

    /// Turns one screen in the paged reader, or most of one in the scrolling reader's console.
    /// - Parameter direction: 1 to read on, -1 to go back.
    private func turnPage(_ direction: Int) {
        guard viewModel.readerMode == .horizontal else {
            // From the page the counter shows, not the one a strip of which is left at the top.
            if direction < 0 {
                goToPage(max(scrollAnchor.page(before: namedPage), 0))
            } else if isAtChapterEnd || namedPage == viewModel.pages.count - 1 {
                openNextEpisode()
            } else {
                goToPage(namedPage + 1)
            }
            return
        }

        let layout = spreadLayout
        let last = layout.spreads.count - (showsChapterEnd ? 0 : 1)
        let current = turnTarget.flatMap { $0.expires > .now ? $0.position : nil }
            ?? (isAtChapterEnd ? layout.spreads.count : layout.spreadIndex(containing: currentPage) ?? 0)
        let target = current + direction
        if target > last { return openNextEpisode() }
        guard target >= 0, let scrollView = scrubber.scrollView else { return }
        // Going back to the page before would undo the turn.
        pagedSettleTask?.cancel()
        // Normally over on arrival; the time only ends a turn that never got there.
        turnTarget = (target, .now.addingTimeInterval(2))
        scrollView.setContentOffset(pagedOffset(at: CGFloat(target), in: scrollView), animated: true)
    }

    // MARK: - End of a chapter

    /// Only after the real last page: not while the chapter is loading, or when part of it failed.
    private var showsChapterEnd: Bool {
        !viewModel.pages.isEmpty && !viewModel.isLoading && viewModel.errorMessage == nil
    }

    private func openNextEpisode() {
        guard viewModel.hasNextEpisode, !viewModel.isLoading else { return }
        currentPage = 0
        viewModel.nextEpisode()
    }

    private var chapterEndCard: some View {
        let nextIndex = viewModel.currentEpisodeIndex + 1
        return ReaderChapterEndCard(
            title: viewModel.currentEpisode?.title ?? "本章",
            nextTitle: viewModel.hasNextEpisode ? viewModel.episodes[nextIndex].title : nil,
            hint: viewModel.readerMode == .vertical
                ? "或继续向上滑"
                : pagingSettings.readsRightToLeft ? "或继续向右滑" : "或继续向左滑",
            onContinue: openNextEpisode,
            onClose: {
                saveProgress()
                dismiss()
            }
        )
    }

    // MARK: - Laptop posture

    /// The flat half of a device standing half open; `nil` in every other posture.
    private var consoleHeight: CGFloat? {
        guard let fold, !fold.isVertical, !viewModel.pages.isEmpty else { return nil }
        let height = contentSize.height - fold.frame.maxY
        return height > 200 ? height : nil
    }

    /// What the console and the crease take from the bottom of the reader.
    private var consoleInset: CGFloat {
        guard consoleHeight != nil, let fold else { return 0 }
        return max(contentSize.height - fold.frame.minY, 0)
    }

    private var foldConsole: some View {
        ReaderFoldConsole(
            pages: viewModel.pages,
            shown: viewModel.readerMode == .vertical ? namedPage..<(namedPage + 1) : shownPages,
            isRightToLeft: readsRightToLeft,
            hasPreviousEpisode: viewModel.hasPreviousEpisode && !viewModel.isLoading,
            hasNextEpisode: viewModel.hasNextEpisode && !viewModel.isLoading,
            imageCache: imageCache,
            imageLoader: imageDataLoader,
            onSelectPage: goToPage,
            onTurn: turnPage,
            onPreviousEpisode: {
                currentPage = 0
                viewModel.previousEpisode()
            },
            onNextEpisode: openNextEpisode
        ) {
            progressRow
        }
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
            .onGeometryChange(for: ReaderTopRowPlacement?.self) { geometry in
                ReaderTopRowPlacement(in: geometry)
            } action: { topRowPlacement = $0 }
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
        .padding(.bottom, viewModel.showToolbar ? 76 : 16)
    }

    // MARK: - Taps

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
        } else if viewModel.readerMode == .horizontal {
            // The edges turn pages, towards the side that was tapped.
            let isLeft = location.x < center
            turnPage(isLeft == pagingSettings.readsRightToLeft ? 1 : -1)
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
        let loaded = scrubFullPages ?? fullPages(around: shown)
        let previewed = (shown.lowerBound - 3)..<(shown.upperBound + 3)
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(viewModel.pages.enumerated()), id: \.offset) { index, page in
                        let spread = layout.spread(containing: index)
                        Group {
                            if loaded.contains(index) {
                                pagedPage(index, page: page, spread: spread, isDouble: layout.isDouble)
                            } else if previewed.contains(index) {
                                pagePreview(index, page: page)
                                    .padding(pageInsets(index, spread: spread, isDouble: layout.isDouble))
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

                    if showsChapterEnd {
                        chapterEndCard
                            // Beside a crease, and above the console, like a page alone.
                            .padding(chapterEndInsets)
                            .containerRelativeFrame(.horizontal)
                            .background(Color(white: 0.1))
                            .id(viewModel.pages.count)
                    }
                }
                .background(ReaderScrollViewFinder { scrubber.scrollView = $0 })
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.never)
            .onScrollPhaseChange { oldPhase, newPhase in
                scrubber.isScrolling = newPhase != .idle
                if newPhase == .interacting {
                    turnTarget = nil
                    pagedSettleTask?.cancel()
                }
                guard oldPhase == .interacting, newPhase != .interacting, isAtChapterEnd,
                      let scrollView = scrubber.scrollView else { return }
                let pulled = pagingSettings.readsRightToLeft
                    ? -scrollView.contentOffset.x
                    : scrollView.contentOffset.x + scrollView.bounds.width - scrollView.contentSize.width
                if pulled > 50 { openNextEpisode() }
            }
            .onAppear {
                settlePagedReader(using: proxy, layout: layout)
                scrubber.apply = { showPagedReader(at: $0) }
            }
            .onScrollGeometryChange(for: PagedScroll.self) { geometry in
                let width = max(geometry.containerSize.width, 1)
                // Unlike the UIKit scroll view's, this offset counts from the first page whichever
                // way the pages run.
                return PagedScroll(
                    containerSize: geometry.containerSize,
                    contentWidth: geometry.contentSize.width,
                    screen: Int((geometry.contentOffset.x / width).rounded())
                )
            } action: { old, new in
                if old.containerSize != new.containerSize {
                    // The scroll view's own size, not the reader's: while the device folds, the
                    // scroll view gets there later, and a position set before that is lost.
                    turnTarget = nil
                    settlePagedReader(using: proxy, layout: spreadLayout)
                } else if isMovedByReader {
                    pagedReaderDidMove(toScreen: new.screen, in: spreadLayout)
                    if turnTarget?.position == new.screen { turnTarget = nil }
                } else if old.screen != new.screen {
                    settlePagedReader(using: proxy, layout: spreadLayout)
                }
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
            pagedSettleTask?.cancel()
        }
    }

    private func pagedPage(_ index: Int, page: ComicPage, spread: Range<Int>, isDouble: Bool) -> some View {
        let pageID = readerPageID(for: index)
        return ZoomableImageView(
            url: page.media.imageURL,
            imageLoader: imageDataLoader,
            imageCache: imageCache,
            decodeTarget: readerDecodeTarget(),
            pageID: pageID,
            fitsWholePage: true,
            horizontalPlacement: placement(of: index, in: spread),
            previewImage: page.media.imageURL.flatMap { ReaderThumbnail.cached(for: $0, in: imageCache) },
            onImageAspectRatio: { aspectRatio in
                guard let pageID else { return }
                pageLayout.record(aspectRatio, for: pageID)
            },
            onSingleTap: handleTap,
            debugRecognizesText: debugRecognizesText,
            translationTarget: shownTranslationTarget
        )
        .accessibilityIdentifier("reader.page.\(index + 1)")
        .padding(pageInsets(index, spread: spread, isDouble: isDouble))
    }

    private var chapterEndInsets: EdgeInsets {
        guard let fold else { return EdgeInsets() }
        return fold.isVertical
            ? EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: contentSize.width - fold.frame.minX)
            : EdgeInsets(top: 0, leading: 0, bottom: consoleInset, trailing: 0)
    }

    private func pagePreview(_ index: Int, page: ComicPage) -> some View {
        ReaderPagePreview(
            url: page.media.imageURL,
            number: index + 1,
            imageCache: imageCache,
            imageLoader: imageDataLoader,
            decodeTarget: readerDecodeTarget(),
            alignment: viewModel.readerMode == .horizontal
                ? previewAlignment(of: index, in: spreadLayout.spread(containing: index))
                : .top
        )
    }

    /// Leading and trailing follow the pages' direction by themselves.
    private func previewAlignment(of page: Int, in spread: Range<Int>) -> Alignment {
        guard spread.count == 2 else { return .center }
        return page == spread.lowerBound ? .trailing : .leading
    }

    private func pageInsets(_ index: Int, spread: Range<Int>, isDouble: Bool) -> EdgeInsets {
        let insets = ReaderFold.insets(
            for: index,
            in: spread,
            isDouble: isDouble,
            isWide: ReaderSpreadLayout.isWide(aspectRatio: aspectRatio(of: index)),
            fold: fold,
            viewportSize: contentSize
        )
        return EdgeInsets(top: 0, leading: insets.leading, bottom: insets.bottom, trailing: insets.trailing)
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
        pagedSettleTask?.cancel()
        let target = isAtChapterEnd ? viewModel.pages.count : layout.spread(containing: currentPage).lowerBound
        // Follows the layout direction by itself: the right edge when pages run from the right.
        let anchor = UnitPoint.leading
        proxy.scrollTo(target, anchor: anchor)
        pagedSettleTask = Task {
            for _ in 0..<2 {
                guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
                proxy.scrollTo(target, anchor: anchor)
            }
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
                            Group {
                                if scrubFullPages?.contains(index) ?? true {
                                    scrolledPage(page, pageID: pageID)
                                } else {
                                    pagePreview(index, page: page)
                                }
                            }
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
                                guard isMovedByReader else { return }
                                scrollAnchor.record(pageIndex: index, frame: frame)
                                scrollingReaderDidMove()
                            }
                            .id(index)
                        }

                        if showsChapterEnd {
                            chapterEndCard
                                .frame(width: viewportWidth, height: min(max(geometry.size.height * 0.7, 320), 520))
                                .id(viewModel.pages.count)
                                .onScrollVisibilityChange(threshold: 0.3) { isVisible in
                                    isAtChapterEnd = isVisible
                                    if isVisible { didFinishEpisode() }
                                }
                        }
                    }
                    .background(ReaderScrollViewFinder { indicatorDrag.scrollView = $0 })
                }
                .onScrollGeometryChange(for: CGFloat.self, of: \.contentOffset.y) { _, _ in
                    indicatorDrag.scrollViewDidMove()
                }
                .onScrollPhaseChange { oldPhase, newPhase, context in
                    scrubber.isScrolling = newPhase != .idle
                    indicatorDrag.scrollPhaseDidChange(to: newPhase)
                    guard oldPhase == .interacting, newPhase != .interacting, showsChapterEnd else { return }
                    let geometry = context.geometry
                    let pulled = geometry.contentOffset.y + geometry.containerSize.height - geometry.contentSize.height
                    if pulled > 70 { openNextEpisode() }
                }
                .scrollIndicators(.automatic)
                .onAppear {
                    scrubber.apply = { showScrollingReader(at: $0, using: proxy) }
                }
                .onChange(of: viewportWidth, initial: true) { oldWidth, newWidth in
                    if oldWidth == newWidth {
                        // Opening: from another mode, or on the page saved last time.
                        scrollAnchor.moveToTop(ofPage: currentPage)
                        updateMostVisiblePage()
                        if currentPage > 0 {
                            proxy.scrollTo(currentPage, anchor: .top)
                            restoreScrollAnchor(using: proxy, viewportSize: geometry.size)
                        } else {
                            scrollAnchor.start(viewportWidth: newWidth)
                        }
                    } else {
                        restoreScrollAnchor(using: proxy, viewportSize: geometry.size)
                    }
                }
                .onChange(of: pageJump) { _, jump in
                    guard let jump else { return }
                    scrollAnchor.moveToTop(ofPage: jump.page)
                    updateMostVisiblePage()
                    restoreScrollAnchor(using: proxy, viewportSize: geometry.size)
                }
            }
        }
        // Pages take their real heights, or the viewport another shape, without any scrolling.
        .onChange(of: findMostVisiblePage()) { updateMostVisiblePage() }
        .overlay {
            ReaderScrollIndicatorLabel(drag: indicatorDrag, text: pageCounter(for: namedPage))
        }
        // Standing half open, the pages scroll in the upright half only.
        .padding(.bottom, consoleInset)
        .ignoresSafeArea()
        .onDisappear {
            anchorRestoreTask?.cancel()
            scrollAnchor.stop()
            indicatorDrag.scrollPhaseDidChange(to: .idle)
        }
    }

    /// The page at the top of the viewport is the one being read.
    private func scrollingReaderDidMove() {
        guard !scrollAnchor.isRestoring else { return }
        updateMostVisiblePage()
        if currentPage != scrollAnchor.pageIndex { currentPage = scrollAnchor.pageIndex }
    }

    private func updateMostVisiblePage() {
        let page = findMostVisiblePage()
        if mostVisiblePage != page { mostVisiblePage = page }
    }

    private func findMostVisiblePage() -> Int {
        scrollAnchor.mostVisiblePage(
            viewportHeight: contentSize.height - consoleInset,
            pageCount: viewModel.pages.count,
            pageHeight: { pageHeight(for: $0, viewportWidth: contentSize.width) }
        )
    }

    private func scrolledPage(_ page: ComicPage, pageID: ReaderPageID?) -> some View {
        ZoomableImageView(
            url: page.media.imageURL,
            imageLoader: imageDataLoader,
            imageCache: imageCache,
            decodeTarget: readerDecodeTarget(),
            pageID: pageID,
            previewImage: page.media.imageURL.flatMap { ReaderThumbnail.cached(for: $0, in: imageCache) },
            onImageAspectRatio: { aspectRatio in
                guard let pageID else { return }
                pageLayout.record(aspectRatio, for: pageID)
            },
            onSingleTap: handleTap,
            debugRecognizesText: debugRecognizesText,
            translationTarget: shownTranslationTarget
        )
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

    private func finishEpisodeIfOnLastPage() {
        // Assigned only once the chapter has loaded, so the last page here is the real one.
        guard !viewModel.pages.isEmpty, viewModel.errorMessage == nil,
              shownPages.contains(viewModel.pages.count - 1) else { return }
        didFinishEpisode()
    }

    private func didFinishEpisode() {
        guard let episode = viewModel.currentEpisode else { return }
        readingProgressManager.markRead(comicId: viewModel.comicId, episodeOrder: episode.order)
    }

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
            topRow
                // Out of the way of the pages going by.
                .opacity(isScrubbing ? 0 : 1)
                .padding(.leading, 16)
                .padding(.trailing, topRowPlacement?.trailing ?? 16)
                .padding(.top, topRowPlacement?.top ?? 8)

            Spacer()

            // The console has all of these.
            if consoleHeight == nil {
                bottomControls
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        // White controls need the dark material whichever theme the app is in.
        .environment(\.colorScheme, .dark)
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.frame(in: .global).minX
        } action: { minX in
            toolbarMinX = minX
        }
        .onGeometryChange(for: CGFloat.self) { geometry in
            let insets = geometry.safeAreaInsets
            return insets.trailing - insets.leading > 40 ? insets.trailing.rounded() : 0
        } action: { width in
            statusColumnWidth = width
        }
        .ignoresSafeArea(edges: topRowPlacement == nil ? [] : .top)
        // The status bar is white too, and has no backdrop of its own.
        .background(alignment: .top) {
            LinearGradient(colors: [.black.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 110)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private var topRow: some View {
        HStack(spacing: 8) {
            Button {
                saveProgress()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: ReaderTopRowPlacement.rowHeight, height: ReaderTopRowPlacement.rowHeight)
                    .contentShape(Circle())
            }
            .readerGlass(in: Circle())
            .accessibilityLabel("关闭")
            .accessibilityIdentifier("reader.close")

            // Leading rather than centred, where an open fold would run through it.
            if let title = viewModel.currentEpisode?.title, !title.isEmpty {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .frame(height: ReaderTopRowPlacement.rowHeight)
                    .readerGlass()
                    .frame(
                        maxWidth: verticalFold.map { max($0.frame.minX - toolbarMinX - 84, 0) },
                        alignment: .leading
                    )
            }

            Spacer(minLength: 0)

            topRowActions
                .padding(.horizontal, 4)
                .frame(height: ReaderTopRowPlacement.rowHeight)
                .readerGlass()
        }
    }

    private var topRowActions: some View {
        HStack(spacing: 0) {
            if translationTarget != nil {
                Button {
                    showsTranslation.toggle()
                } label: {
                    Text(showsTranslation ? "译文" : "翻译")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(showsTranslation ? Color.accentPink : Color.gray.opacity(0.5)))
                        .padding(.horizontal, 6)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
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
                topRowIcon(debugRecognizesText ? "text.viewfinder" : "viewfinder")
            }
            .accessibilityLabel("文字识别调试")
            .accessibilityIdentifier("reader.debugTextRecognition")
#endif

            Button {
                viewModel.setReaderMode(viewModel.readerMode == .horizontal ? .vertical : .horizontal)
            } label: {
                topRowIcon(viewModel.readerMode == .horizontal ? "arrow.up.arrow.down" : "arrow.left.arrow.right")
            }
            .accessibilityLabel(viewModel.readerMode == .horizontal ? "改为上下滚动" : "改为左右翻页")
            .accessibilityIdentifier("reader.toggleMode")

            if viewModel.readerMode == .horizontal {
                pagingMenu
            }
        }
    }

    private func topRowIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.subheadline.weight(.semibold))
            .frame(width: 40, height: ReaderTopRowPlacement.rowHeight)
            .contentShape(Rectangle())
    }

    private var verticalFold: ReaderFold? {
        fold.flatMap { $0.isVertical ? $0 : nil }
    }

    /// Down the side the pages scroll along, leaving the bottom of the screen to them. The scroll
    /// indicator beside it is what moves through the chapter, so this only says where.
    private var sideControls: some View {
        VStack(spacing: 0) {
            sideEpisodeButton(
                "上一章",
                icon: "backward.end.fill",
                isAvailable: viewModel.hasPreviousEpisode
            ) {
                currentPage = 0
                viewModel.previousEpisode()
            }
            .accessibilityIdentifier("reader.previousEpisode")

            VStack(spacing: 3) {
                Text("\(namedPage + 1)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                Capsule()
                    .fill(.white.opacity(0.35))
                    .frame(width: 16, height: 1)
                Text("\(viewModel.pages.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pageCounter(for: namedPage))
            .accessibilityAddTraits(.isStaticText)

            sideEpisodeButton(
                "下一章",
                icon: "forward.end.fill",
                isAvailable: viewModel.hasNextEpisode
            ) {
                currentPage = 0
                viewModel.nextEpisode()
            }
            .accessibilityIdentifier("reader.nextEpisode")
        }
        .frame(width: 48)
        .readerGlass()
        .modifier(ReaderHiddenByIndicatorDrag(drag: indicatorDrag))
    }

    private func sideEpisodeButton(
        _ title: String,
        icon: String,
        isAvailable: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.subheadline)
                .rotationEffect(.degrees(90))
                .frame(width: 48, height: 52)
                .contentShape(Rectangle())
        }
        .disabled(!isAvailable || viewModel.isLoading)
        .opacity(isAvailable ? 1 : 0.35)
        .accessibilityLabel(title)
    }

    /// Held like a book, the row splits either side of the crease instead of crossing it.
    @ViewBuilder
    private var bottomControls: some View {
        if viewModel.readerMode == .vertical {
            sideControls
                // Clear of the scroll indicator, and within a thumb's reach. Where the clock has a
                // column of its own, in that column.
                .padding(.trailing, 8)
                .offset(x: statusColumnWidth)
                .padding(.bottom, 56)
                .frame(maxWidth: .infinity, alignment: .trailing)
        } else if let verticalFold {
            HStack(spacing: 0) {
                progressRow
                    .padding(.horizontal, 18)
                    .frame(height: 48)
                    .readerGlass()
                    .frame(width: max(verticalFold.frame.minX - toolbarMinX - 16, 0))
                Color.clear
                    .frame(width: verticalFold.frame.width, height: 1)
                HStack(spacing: 0) {
                    previousEpisodeButton
                    Spacer()
                    nextEpisodeButton
                }
                .frame(height: 48)
                .readerGlass()
            }
        } else {
            HStack(spacing: 4) {
                previousEpisodeButton
                progressRow
                nextEpisodeButton
            }
            .frame(height: 48)
            .readerGlass()
            .frame(maxWidth: 760)
        }
    }

    private var showsEpisodeButtonTitles: Bool { contentSize.width >= 600 }

    private var previousEpisodeButton: some View {
        Button {
            currentPage = 0
            viewModel.previousEpisode()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "backward.end.fill")
                if showsEpisodeButtonTitles { Text("上一章") }
            }
            .episodeButtonLabel()
        }
        .disabled(!viewModel.hasPreviousEpisode || viewModel.isLoading)
        .opacity(viewModel.hasPreviousEpisode ? 1 : 0.35)
        .accessibilityLabel("上一章")
        .accessibilityIdentifier("reader.previousEpisode")
    }

    private var nextEpisodeButton: some View {
        Button {
            currentPage = 0
            viewModel.nextEpisode()
        } label: {
            HStack(spacing: 6) {
                if showsEpisodeButtonTitles { Text("下一章") }
                Image(systemName: "forward.end.fill")
            }
            .episodeButtonLabel()
        }
        .disabled(!viewModel.hasNextEpisode || viewModel.isLoading)
        .opacity(viewModel.hasNextEpisode ? 1 : 0.35)
        .accessibilityLabel("下一章")
        .accessibilityIdentifier("reader.nextEpisode")
    }

    // MARK: - Progress

    /// The page the counters show.
    private var namedPage: Int {
        viewModel.readerMode == .vertical ? mostVisiblePage : currentPage
    }

    private var readsRightToLeft: Bool {
        viewModel.readerMode == .horizontal && pagingSettings.readsRightToLeft
    }

    private var progressRow: some View {
        ReaderProgressSlider(
            page: namedPage,
            pageCount: viewModel.pages.count,
            isRightToLeft: readsRightToLeft,
            counter: pageCounter(for:),
            onBegin: beginScrubbing,
            onMove: { scrubber.move(to: scrubPosition(atPage: $0)) },
            onEnd: finishScrubbing(at:),
            onStep: goToPage
        )
    }

    /// The scrubber's units: screens when paging, pages when scrolling.
    private func scrubPosition(atPage page: Double) -> CGFloat {
        viewModel.readerMode == .horizontal ? spreadLayout.scrubPosition(atPage: page) : page
    }

    private func fullPages(around shown: Range<Int>) -> Range<Int> {
        (shown.lowerBound - 3)..<(shown.upperBound + 3)
    }

    private var shownPages: Range<Int> {
        viewModel.readerMode == .horizontal
            ? spreadLayout.spread(containing: currentPage)
            : currentPage..<(currentPage + 1)
    }

    private func beginScrubbing() {
        anchorRestoreTask?.cancel()
        scrollAnchor.endRestoring()
        pagedSettleTask?.cancel()
        scrubFullPages = fullPages(around: shownPages)
        withAnimation(.easeOut(duration: 0.15)) { isScrubbing = true }
        let start = viewModel.readerMode == .horizontal
            ? CGFloat(spreadLayout.spreadIndex(containing: currentPage) ?? 0)
            : CGFloat(scrollAnchor.pageIndex) + scrollAnchor.fraction
        scrubber.begin(at: start)
    }

    /// Loads pages in full once the finger rests on one, so it can be looked at before letting go.
    private func scrubDidReach(_ page: Int) {
        scrubRestTask?.cancel()
        scrubRestTask = Task {
            guard (try? await Task.sleep(for: .milliseconds(180))) != nil, isScrubbing else { return }
            scrubFullPages = fullPages(around: shownPages)
        }
    }

    private func finishScrubbing(at page: Int) {
        guard isScrubbing else { return goToPage(page) }
        scrubber.finish(at: scrubPosition(atPage: Double(page))) {
            endScrubbing()
            // Lands exactly on the page, whatever the last frame rounded to.
            goToPage(page)
            finishEpisodeIfOnLastPage()
            scheduleImagePrefetch(around: page)
            scheduleTranslationPrefetch(around: page)
        }
    }

    private func endScrubbing() {
        scrubber.cancel()
        // The reader this was about may be gone before it came to rest.
        scrubber.isScrolling = false
        scrubRestTask?.cancel()
        scrubFullPages = nil
        guard isScrubbing else { return }
        withAnimation(.easeOut(duration: 0.2)) { isScrubbing = false }
    }

    private func showPagedReader(at position: CGFloat) {
        guard let scrollView = scrubber.scrollView else { return }
        scrollView.contentOffset = pagedOffset(at: position, in: scrollView)
    }

    /// Every spread, and the card after them, is as wide as the scroll view.
    private func pagedOffset(at position: CGFloat, in scrollView: UIScrollView) -> CGPoint {
        let width = scrollView.bounds.width
        let distance = position * width
        return CGPoint(
            x: pagingSettings.readsRightToLeft ? scrollView.contentSize.width - width - distance : distance,
            y: scrollView.contentOffset.y
        )
    }

    private func showScrollingReader(at position: CGFloat, using proxy: ScrollViewProxy) {
        let page = min(max(Int(position), 0), max(viewModel.pages.count - 1, 0))
        proxy.scrollTo(page, anchor: ReaderScrollAnchor.scrollAnchor(
            fraction: position - CGFloat(page),
            pageHeight: pageHeight(for: page, viewportWidth: contentSize.width),
            viewportHeight: contentSize.height - consoleInset
        ))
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
            topRowIcon("book")
        }
        .accessibilityLabel("翻页设置")
        .accessibilityIdentifier("reader.pagingMenu")
    }
}

private extension View {
    func episodeButtonLabel() -> some View {
        font(.subheadline)
            .padding(.horizontal, 14)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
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
