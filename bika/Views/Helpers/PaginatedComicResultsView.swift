import SwiftUI

/// Pages of comics, scrolled through as one list.
struct PaginatedComicResultsView<Header: View>: View {
    let pager: ComicPager
    let emptyMessage: String
    let pendingRestoreComicID: String?
    let identifierPrefix: String
    let onConsumePendingRestoreComicID: () -> Void
    let onRememberNavigationAnchor: (String) -> Void
    /// What to show of a page, and in which order.
    let arrange: ([Comic]) -> [Comic]
    @Binding var previewImageURL: URL?
    @ViewBuilder let header: () -> Header

    var body: some View {
        ComicSplitView { context in
            ComicPagesList(
                pager: pager,
                emptyMessage: emptyMessage,
                pendingRestoreComicID: pendingRestoreComicID,
                identifierPrefix: identifierPrefix,
                onConsumePendingRestoreComicID: onConsumePendingRestoreComicID,
                onRememberNavigationAnchor: onRememberNavigationAnchor,
                arrange: arrange,
                context: context,
                previewImageURL: $previewImageURL,
                header: header
            )
        }
        .imagePreviewSheet(url: $previewImageURL)
    }
}

private struct ComicPagesList<Header: View>: View {
    let pager: ComicPager
    let emptyMessage: String
    let pendingRestoreComicID: String?
    let identifierPrefix: String
    let onConsumePendingRestoreComicID: () -> Void
    let onRememberNavigationAnchor: (String) -> Void
    let arrange: ([Comic]) -> [Comic]
    let context: ComicSplitContext
    @Binding var previewImageURL: URL?
    @ViewBuilder let header: () -> Header

    @Environment(\.colorScheme) private var colorScheme
    @State private var positions = ComicPagePositions()
    @State private var hasRestored = false

    private let topAnchorID = "paginatedComicResults.top"
    private var showsControls: Bool { pager.totalPages > 1 && pager.currentPage > 0 }

    /// The end of the list, for deciding when to add to it.
    private struct EndDistance: Equatable {
        let isNear: Bool
        let contentHeight: CGFloat
    }

    var body: some View {
        ScrollViewReader { proxy in
            HStack(spacing: 0) {
                scrollView
                    .overlay(alignment: .bottomTrailing) {
                        if showsControls, !context.isSplit {
                            controls(using: proxy)
                                .padding(.trailing, 10)
                                .padding(.bottom, 20)
                        }
                    }

                // Beside a list this narrow rather than over it.
                if showsControls, context.isSplit {
                    controls(using: proxy)
                        .padding(.trailing, 10)
                        .padding(.bottom, 20)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .onChange(of: pager.pages.isEmpty, initial: true) { _, isEmpty in
                guard !isEmpty, !hasRestored else { return }
                hasRestored = true
                restoreSavedPosition(using: proxy)
            }
            .onChange(of: context.isSplit) { keepPlace(using: proxy) }
        }
        .alert("加载失败", isPresented: Binding(
            get: { pager.errorMessage != nil && !pager.pages.isEmpty },
            set: { if !$0 { pager.errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(pager.errorMessage ?? "")
        }
    }

    // MARK: - List

    private var scrollView: some View {
        ScrollView {
            Color.clear
                .frame(height: 0)
                .id(topAnchorID)

            header()

            if !pager.pages.isEmpty {
                if isEmpty {
                    message(emptyMessage)
                } else {
                    pages
                }
            } else if pager.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 300)
            } else if let errorMessage = pager.errorMessage {
                VStack(spacing: 12) {
                    Text("加载失败")
                        .font(.headline)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(Color.secondaryText(for: colorScheme))
                        .multilineTextAlignment(.center)
                    Button("重试") {
                        Task { await pager.retry() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.accentPink)
                }
                .frame(maxWidth: .infinity, minHeight: 300)
                .padding(.horizontal, 24)
            }
        }
        // Over the old pages, which stay until the ones asked for are here.
        .overlay {
            if pager.isLoading, !pager.pages.isEmpty {
                ProgressView()
                    .controlSize(.large)
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .onScrollGeometryChange(for: EndDistance.self) { geometry in
            let below = geometry.contentSize.height - geometry.visibleRect.maxY
            return EndDistance(
                isNear: below < geometry.containerSize.height * 1.5,
                contentHeight: geometry.contentSize.height
            )
        } action: { _, end in
            guard end.isNear, addsPagesUnasked else { return }
            Task { await pager.loadNext() }
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.visibleRect.height } action: { _, height in
            positions.viewportHeight = height
            updateCurrentPage()
        }
        .onScrollGeometryChange(for: ScrollEnds.self) { geometry in
            ScrollEnds(
                isAtStart: geometry.contentOffset.y + geometry.contentInsets.top <= 1,
                isAtEnd: geometry.visibleRect.maxY >= geometry.contentSize.height - 1
            )
        } action: { _, ends in
            positions.ends = ends
            updateCurrentPage()
        }
    }

    private var pages: some View {
        LazyVStack(spacing: 10) {
            if pager.hasPrevious, let first = pager.pages.first?.number {
                previousPageButton(first - 1)
            }

            ForEach(pager.pages) { page in
                VStack(spacing: 10) {
                    if page.number > 1 { pageMark(page) }
                    LazyVGrid(columns: .comicCards, spacing: 10) {
                        ForEach(arrange(page.comics)) { comic in
                            card(comic)
                        }
                    }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .scrollView) } action: { frame in
                    positions.frames[page.number] = frame
                    updateCurrentPage()
                }
                .onDisappear { positions.frames[page.number] = nil }
            }

            end
        }
        .padding(.horizontal)
        .padding(.bottom, 10)
    }

    private func card(_ comic: Comic) -> some View {
        Button {
            onRememberNavigationAnchor(comic.id)
            context.open(comic.id)
        } label: {
            ComicCardView(comic: comic, previewImageURL: $previewImageURL)
                .overlay {
                    if context.selectedComicID == comic.id {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.accentPink, lineWidth: 2)
                    }
                }
        }
        .buttonStyle(.plain)
        .id(comic.id)
        .accessibilityIdentifier("\(identifierPrefix).\(comic.id)")
        .accessibilityAddTraits(context.selectedComicID == comic.id ? .isSelected : [])
    }

    private func pageMark(_ page: ComicPager.Page) -> some View {
        HStack(spacing: 12) {
            line
            Text(arrange(page.comics).isEmpty ? "第 \(page.number) 页 · 没有可显示的漫画" : "第 \(page.number) 页")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Color.secondaryText(for: colorScheme))
                .fixedSize()
            line
        }
        .padding(.vertical, 4)
        .accessibilityAddTraits(.isHeader)
    }

    private var line: some View {
        Rectangle()
            .fill(Color.secondaryText(for: colorScheme).opacity(0.3))
            .frame(height: 1)
    }

    private func previousPageButton(_ page: Int) -> some View {
        Button {
            Task { await pager.loadPrevious() }
        } label: {
            HStack(spacing: 8) {
                if pager.isLoadingPrevious {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "chevron.up")
                }
                Text("前面还有 · 加载第 \(page) 页")
            }
            .font(.subheadline)
            .foregroundStyle(Color.accentPink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(pager.isLoadingPrevious)
        .accessibilityIdentifier("pagination.loadPrevious")
    }

    @ViewBuilder
    private var end: some View {
        if let last = pager.pages.last?.number {
            if let errorMessage = pager.nextErrorMessage {
                VStack(spacing: 8) {
                    Text("第 \(last + 1) 页加载失败：\(errorMessage)")
                        .font(.caption)
                        .foregroundStyle(Color.secondaryText(for: colorScheme))
                        .multilineTextAlignment(.center)
                    Button("重试") { Task { await pager.loadNext() } }
                        .buttonStyle(.bordered)
                        .tint(Color.accentPink)
                        .accessibilityIdentifier("pagination.retryNext")
                }
                .frame(maxWidth: .infinity, minHeight: 80)
            } else if pager.hasNext, addsPagesUnasked || pager.isLoadingNext {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else if pager.hasNext {
                Button("继续加载第 \(last + 1) 页") { Task { await pager.loadNext() } }
                    .buttonStyle(.bordered)
                    .tint(Color.accentPink)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else if pager.totalPages > 1 {
                Text("到底了")
                    .font(.caption)
                    .foregroundStyle(Color.secondaryText(for: colorScheme))
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(Color.secondaryText(for: colorScheme))
            .frame(maxWidth: .infinity, minHeight: 300)
    }

    /// Nothing to show and nothing more to come.
    private var isEmpty: Bool {
        !pager.hasNext && !pager.hasPrevious && pager.pages.allSatisfy { arrange($0.comics).isEmpty }
    }

    /// Not after a failure, and not on and on where everything is being hidden, as with most of
    /// the list in blocked categories.
    private var addsPagesUnasked: Bool {
        guard pager.nextErrorMessage == nil else { return false }
        let recent = pager.pages.suffix(3)
        return recent.count < 3 || recent.contains { !arrange($0.comics).isEmpty }
    }

    // MARK: - Position

    private func controls(using proxy: ScrollViewProxy) -> some View {
        ComicPageControls(
            pager: pager,
            onTurn: { page in
                Task { if await pager.reach(page) { scroll(to: page, using: proxy) } }
            },
            onJump: { page in
                Task { if await pager.jump(to: page) { scroll(to: page, using: proxy) } }
            },
            onGoBack: {
                Task { if let page = await pager.goBack() { scroll(to: page, using: proxy) } }
            }
        )
    }

    private func updateCurrentPage() {
        positions.rememberPlace()
        guard let first = pager.pages.first?.number, let last = pager.pages.last?.number,
              let page = ComicPager.pageInView(
                  frames: positions.frames,
                  viewportHeight: positions.viewportHeight,
                  first: first,
                  last: last,
                  isAtStart: positions.ends.isAtStart,
                  isAtEnd: positions.ends.isAtEnd
              ),
              pager.contains(page), page != pager.currentPage else { return }
        pager.currentPage = page
    }

    private func scroll(to page: Int, using proxy: ScrollViewProxy) {
        settle {
            if page == 1 {
                proxy.scrollTo(topAnchorID, anchor: .top)
            } else {
                proxy.scrollTo(page, anchor: .top)
            }
        }
    }

    private func restoreSavedPosition(using proxy: ScrollViewProxy) {
        guard let comicID = pendingRestoreComicID else { return }
        if pager.comics.contains(where: { $0.id == comicID }) {
            settle { proxy.scrollTo(comicID, anchor: .top) }
        }
        onConsumePendingRestoreComicID()
    }

    /// The cards change width with the list, and everything moves.
    private func keepPlace(using proxy: ScrollViewProxy) {
        guard let place = positions.place else { return }
        // Not past it yet, so what is above the pages is still on screen.
        guard place.fraction > 0 || place.page != pager.pages.first?.number else {
            return settle { proxy.scrollTo(topAnchorID, anchor: .top) }
        }
        settle {
            proxy.scrollTo(place.page, anchor: ReaderScrollAnchor.scrollAnchor(
                fraction: place.fraction,
                pageHeight: positions.frames[place.page]?.height ?? 0,
                viewportHeight: positions.viewportHeight
            ))
        }
    }

    /// Twice: the first time lays out the rows there, whose heights were only estimated.
    private func settle(_ scroll: @escaping () -> Void) {
        Task {
            for _ in 0..<2 {
                try? await Task.sleep(for: .milliseconds(40))
                scroll()
            }
        }
    }
}

/// Which ends of the list are in the viewport; both, where all of it fits.
private struct ScrollEnds: Equatable {
    let isAtStart: Bool
    let isAtEnd: Bool
}

/// Where the pages are in the viewport. Not observable: it changes on every scroll tick.
private final class ComicPagePositions {
    var frames: [Int: CGRect] = [:]
    var viewportHeight: CGFloat = 0
    var ends = ScrollEnds(isAtStart: true, isAtEnd: false)

    /// The page at the top of the viewport, and how much of it is above. Stays when the list is
    /// covered, and its pages go.
    private(set) var place: (page: Int, fraction: CGFloat)?

    func rememberPlace() {
        guard let (page, frame) = frames.filter({ $0.value.maxY > 0 }).min(by: { $0.key < $1.key }),
              frame.height > 0 else { return }
        place = (page, min(max(-frame.minY / frame.height, 0), 1))
    }
}
