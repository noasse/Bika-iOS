import SwiftUI

struct ComicDetailView: View {
    let comicId: String
    @State private var viewModel: ComicDetailViewModel
    @State private var showReader = false
    @State private var selectedEpisodeIndex = 0
    @State private var resumePageIndex = 0
    @State private var syncedReadingProgress: ReadingProgressManager.Progress?
    @State private var previewImageURL: URL?
    /// Open the reader where it was left, once the chapters are here.
    @State private var isResumePending: Bool
    @State private var availableSize = CGSize.zero
    @State private var fold: ReaderFold?
    @Environment(\.colorScheme) private var colorScheme
    /// The title over both is the list's.
    private let isBesideList: Bool
    private let readingProgressManager: ReadingProgressManager
    private let readingHistoryManager: ReadingHistoryManager

    init(
        comicId: String,
        resumesReading: Bool = false,
        isBesideList: Bool = false,
        readingProgressManager: ReadingProgressManager? = nil,
        readingHistoryManager: ReadingHistoryManager? = nil
    ) {
        self.comicId = comicId
        self.isBesideList = isBesideList
        self.readingProgressManager = readingProgressManager ?? .shared
        self.readingHistoryManager = readingHistoryManager ?? .shared
        _isResumePending = State(initialValue: resumesReading)
        _viewModel = State(initialValue: ComicDetailViewModel(comicId: comicId))
    }

    var body: some View {
        Group {
            if !viewModel.isLoading, let detail = viewModel.detail, let sidebarWidth {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView { summary(detail, isSidebar: true).padding(.vertical) }
                        .scrollIndicators(.never)
                        .frame(width: sidebarWidth)
                    ScrollView { reading(detail).padding(.vertical) }
                        .padding(.leading, fold?.frame.width ?? 0)
                }
            } else {
                singleColumn
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { availableSize = $0 }
        .onGeometryChange(for: ReaderFold?.self) { ReaderFold(in: $0) } action: { fold = $0 }
        .background(Color.mainBg(for: colorScheme))
        .modifier(DetailTitle(isShown: !isBesideList))
        .alert("操作失败", isPresented: actionErrorIsPresented) {
            Button("确定", role: .cancel) {
                viewModel.actionErrorMessage = nil
            }
        } message: {
            Text(viewModel.actionErrorMessage ?? "")
        }
        .fullScreenCover(isPresented: $showReader) {
            ComicReaderView(
                comicId: comicId,
                episodes: viewModel.episodes,
                startEpisodeIndex: selectedEpisodeIndex,
                startPageIndex: resumePageIndex,
                readingProgressManager: readingProgressManager
            )
        }
        .preference(key: ReaderIsOpenKey.self, value: showReader)
        .onChange(of: showReader) { _, isShowing in
            guard let detail = viewModel.detail else { return }
            if isShowing {
                recordReadingHistory(for: detail)
            } else {
                syncedReadingProgress = readingProgressManager.get(comicId: comicId)
                recordReadingHistory(for: detail)
            }
        }
        .onChange(of: viewModel.episodes.count) { _, count in
            guard count > 0, isResumePending else { return }
            isResumePending = false
            startReading()
        }
        .imagePreviewSheet(url: $previewImageURL)
        .task {
            await viewModel.load()
            syncedReadingProgress = readingProgressManager.get(comicId: comicId)
            await readingHistoryManager.syncProgressFromCloud(for: comicId)
            syncedReadingProgress = readingProgressManager.get(comicId: comicId)
        }
    }

    /// Width of the summary beside the chapters; `nil` where there is only room for one
    /// column. On a half-open device the two sides are the two halves of the screen.
    private var sidebarWidth: CGFloat? {
        guard availableSize.width >= 700 else { return nil }
        if let fold, fold.isVertical { return max(fold.frame.minX, 0) }
        return min(availableSize.width * 0.4, 380)
    }

    private var singleColumn: some View {
        ScrollView {
            if viewModel.isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 400)
            } else if let detail = viewModel.detail {
                VStack(alignment: .leading, spacing: 16) {
                    summary(detail, isSidebar: false)
                    reading(detail)
                }
                .padding(.vertical)
            } else if let error = viewModel.errorMessage {
                VStack(spacing: 12) {
                    Text("加载详情失败")
                        .font(.headline)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(Color.secondaryText(for: colorScheme))
                        .multilineTextAlignment(.center)
                    Button("重试") {
                        Task { await viewModel.load() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.accentPink)
                    .accessibilityIdentifier("comicDetail.error.retry")
                }
                .frame(maxWidth: .infinity, minHeight: 400)
                .padding(.horizontal, 24)
            } else {
                Text("暂无详情")
                    .foregroundStyle(Color.secondaryText(for: colorScheme))
                    .frame(maxWidth: .infinity, minHeight: 400)
            }
        }
    }

    private var commentEntryLabel: String {
        if let count = viewModel.commentEntryCount {
            return "查看评论 (\(count)条)"
        }

        return "查看评论"
    }

    private var actionErrorIsPresented: Binding<Bool> {
        Binding(
            get: { viewModel.actionErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.actionErrorMessage = nil
                }
            }
        )
    }

    private func summary(_ detail: ComicDetail, isSidebar: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ComicDetailHeaderSection(
                detail: detail,
                colorScheme: colorScheme,
                isStacked: isSidebar,
                onPreviewImage: { previewImageURL = detail.thumb?.imageURL }
            )

            if let start = readingStart {
                ContinueReadingSection(title: start.title, action: startReading)
                    .accessibilityIdentifier(
                        start.isNew ? "comicDetail.startReading" : "comicDetail.continueReading"
                    )
            }

            ComicDetailActionsSection(
                detail: detail,
                isDisabled: viewModel.isPerformingAction,
                onToggleLike: { Task { await viewModel.toggleLike() } },
                onToggleFavourite: { Task { await viewModel.toggleFavourite() } }
            )

            if let categories = detail.categories, !categories.isEmpty {
                ComicCategoriesSection(categories: categories)
            }

            if let tags = detail.tags, !tags.isEmpty {
                ComicTagsSection(tags: tags, colorScheme: colorScheme)
            }

            if let description = detail.description, !description.isEmpty {
                ComicDescriptionSection(description: description, colorScheme: colorScheme)
            }
        }
    }

    private func reading(_ detail: ComicDetail) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ComicEpisodesSection(
                episodes: viewModel.episodes,
                readOrders: readingProgressManager.readEpisodeOrders(comicId: comicId),
                currentOrder: progress?.episodeOrder,
                isLoading: viewModel.isLoadingEpisodes,
                errorMessage: viewModel.episodesError,
                colorScheme: colorScheme,
                onSelectEpisode: selectEpisode(at:),
                onRetry: { Task { await viewModel.reloadEpisodes() } }
            )

            ComicCommentEntrySection(
                label: commentEntryLabel,
                colorScheme: colorScheme,
                comicId: comicId
            )

            RecommendedComicsSection(
                comics: viewModel.recommended,
                isLoading: viewModel.isLoadingRecommended,
                errorMessage: viewModel.recommendedError,
                colorScheme: colorScheme,
                onRetry: { Task { await viewModel.loadRecommended() } }
            )
        }
    }

    private var progress: ReadingProgressManager.Progress? {
        syncedReadingProgress ?? readingProgressManager.get(comicId: comicId)
    }

    private var readingStart: ReadingStart? {
        ReadingStart(
            episodes: viewModel.episodes,
            progress: progress,
            readOrders: readingProgressManager.readEpisodeOrders(comicId: comicId)
        )
    }

    private func startReading() {
        guard let start = readingStart else { return }
        selectedEpisodeIndex = start.episodeIndex
        resumePageIndex = start.pageIndex
        showReader = true
    }

    private func selectEpisode(at index: Int) {
        selectedEpisodeIndex = index
        resumePageIndex = 0
        showReader = true
    }

    private func recordReadingHistory(for detail: ComicDetail) {
        readingHistoryManager.record(
            comicId: comicId,
            title: detail.title,
            thumbPath: detail.thumb?.path ?? "",
            thumbServer: detail.thumb?.fileServer,
            author: detail.author
        )
    }
}

/// Where the detail page's main button opens the reader.
nonisolated struct ReadingStart: Equatable {
    let episodeIndex: Int
    let pageIndex: Int
    let title: String
    /// Nothing read yet.
    let isNew: Bool

    /// The page the reader was left on; the next chapter after one read to the end; the first
    /// chapter of a new comic. `nil` while there are no chapters.
    init?(episodes: [Episode], progress: ReadingProgressManager.Progress?, readOrders: Set<Int>) {
        guard let first = episodes.first else { return nil }
        guard let progress,
              let current = episodes.firstIndex(where: { $0.order == progress.episodeOrder }) else {
            episodeIndex = 0
            pageIndex = 0
            title = "开始阅读 \(first.title)"
            isNew = true
            return
        }
        isNew = false
        // A chapter being read again, from the start, is not done with.
        if readOrders.contains(progress.episodeOrder), progress.pageIndex > 0, current + 1 < episodes.count {
            episodeIndex = current + 1
            pageIndex = 0
            title = "接着看 \(episodes[current + 1].title)"
        } else {
            episodeIndex = current
            pageIndex = progress.pageIndex
            title = "继续阅读 \(episodes[current].title) · 第 \(progress.pageIndex + 1) 页"
        }
    }
}

private struct DetailTitle: ViewModifier {
    let isShown: Bool

    func body(content: Content) -> some View {
        if isShown {
            content
                .navigationTitle("详情")
                .navigationBarTitleDisplayMode(.inline)
        } else {
            content
        }
    }
}
