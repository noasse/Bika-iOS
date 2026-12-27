import SwiftUI

nonisolated enum ComicResultsQuery: Sendable {
    case favourites
    case author(String)
    case tag(String)

    var pageStorageKey: String {
        switch self {
        case .favourites:
            return "lastPage_favourites"
        case .author(let author):
            return "lastPage_author_\(author)"
        case .tag(let keyword):
            return "lastPage_tag_\(keyword)"
        }
    }

    var restorationKey: String {
        switch self {
        case .favourites:
            return "comicResults_favourites"
        case .author(let author):
            return "comicResults_author_\(author)"
        case .tag(let keyword):
            return "comicResults_tag_\(keyword)"
        }
    }

    var requiresCanonicalMetrics: Bool {
        switch self {
        case .author:
            return true
        case .favourites, .tag:
            return false
        }
    }

    func loadPage(
        using client: any APIClientProtocol,
        page: Int,
        sort: SortMode
    ) async throws -> APIResponse<ComicsData> {
        switch self {
        case .favourites:
            return try await client.send(.favourites(page: page, sort: sort))
        case .author(let author):
            return try await loadExpandedSearch(using: client, keyword: author, page: page, sort: sort)
        case .tag(let keyword):
            return try await loadExpandedSearch(using: client, keyword: keyword, page: page, sort: sort)
        }
    }

    private func loadExpandedSearch(
        using client: any APIClientProtocol,
        keyword: String,
        page: Int,
        sort: SortMode
    ) async throws -> APIResponse<ComicsData> {
        let keywords = SearchKeywordExpander.keywords(for: keyword)
        guard let firstKeyword = keywords.first else {
            return try await client.send(.search(keyword: keyword, page: page, sort: sort))
        }
        guard keywords.count > 1 else {
            return try await client.send(.search(keyword: firstKeyword, page: page, sort: sort))
        }

        var loadedPages: [PaginatedResponse<Comic>] = []
        var firstError: Error?
        var responseCode = 200
        var responseMessage = "success"

        for keyword in keywords {
            do {
                let response: APIResponse<ComicsData> = try await client.send(
                    .search(keyword: keyword, page: page, sort: sort)
                )
                responseCode = response.code
                responseMessage = response.message
                if let page = response.data?.comics {
                    loadedPages.append(page)
                }
            } catch {
                if firstError == nil {
                    firstError = error
                }
            }
        }

        if loadedPages.isEmpty, let firstError {
            throw firstError
        }

        let mergedPage = SearchResultMerger.mergedPage(from: loadedPages)
        return APIResponse(
            code: responseCode,
            message: responseMessage,
            data: mergedPage.map { ComicsData(comics: $0) }
        )
    }
}

@Observable
final class ComicResultsViewModel {
    let pager = ComicPager()
    var sortMode: SortMode = .defaultSort
    var pendingRestoreComicID: String?

    let query: ComicResultsQuery

    private let keyValueStore: any KeyValueStore
    private let navigationStateStore: NavigationStateStore
    private var initialPage: Int

    init(
        query: ComicResultsQuery,
        client: any APIClientProtocol = APIClient.shared,
        keyValueStore: any KeyValueStore = AppDependencies.shared.keyValueStore,
        navigationStateStore: NavigationStateStore = .shared
    ) {
        self.query = query
        self.keyValueStore = keyValueStore
        self.navigationStateStore = navigationStateStore
        initialPage = max(keyValueStore.integer(forKey: query.pageStorageKey), 1)

        if let savedState = navigationStateStore.comicListState(for: query.restorationKey) {
            sortMode = SortMode(rawValue: savedState.sortModeRawValue) ?? .defaultSort
            initialPage = max(savedState.currentPage, 1)
            pendingRestoreComicID = savedState.anchorComicID
        }

        pager.fetch = { [weak self] page in
            guard let self else { return nil }
            return try await query.loadPage(using: client, page: page, sort: sortMode).data?.comics
        }
        if query.requiresCanonicalMetrics {
            pager.complete = { comics in
                let metrics = await Self.loadCanonicalMetrics(
                    for: comics,
                    using: client,
                    maximumConcurrentRequests: 4
                )
                return comics.map { comic in
                    guard let metrics = metrics[comic.id] else { return comic }
                    return comic.replacingCanonicalStats(
                        totalViews: metrics.totalViews,
                        totalLikes: metrics.totalLikes
                    )
                }
            }
        }
    }

    func loadFirstPage() async {
        guard pager.pages.isEmpty else { return }
        await pager.load(initialPage)
    }

    func changeSort(_ mode: SortMode) async {
        guard mode != sortMode else { return }
        sortMode = mode
        pendingRestoreComicID = nil
        pager.reset()
        saveNavigationState()
        await pager.load(1)
    }

    func persistPage() {
        guard pager.currentPage > 0 else { return }
        keyValueStore.set(pager.currentPage, forKey: query.pageStorageKey)
        saveNavigationState()
    }

    func rememberNavigationAnchor(comicID: String) {
        pendingRestoreComicID = comicID
        saveNavigationState()
    }

    func consumePendingRestoreComicID() {
        pendingRestoreComicID = nil
        saveNavigationState()
    }

    private nonisolated static func loadCanonicalMetrics(
        for comics: [Comic],
        using client: any APIClientProtocol,
        maximumConcurrentRequests: Int
    ) async -> [String: ComicCanonicalMetrics] {
        guard !comics.isEmpty, maximumConcurrentRequests > 0 else { return [:] }

        return await withTaskGroup(
            of: (String, ComicCanonicalMetrics?).self,
            returning: [String: ComicCanonicalMetrics].self
        ) { group in
            var nextComicIndex = 0
            let initialRequestCount = min(maximumConcurrentRequests, comics.count)

            for _ in 0..<initialRequestCount {
                let comic = comics[nextComicIndex]
                nextComicIndex += 1
                group.addTask {
                    await Self.canonicalMetrics(for: comic, using: client)
                }
            }

            var result: [String: ComicCanonicalMetrics] = [:]
            while let (comicID, metrics) = await group.next() {
                guard !Task.isCancelled else {
                    group.cancelAll()
                    break
                }

                if let metrics {
                    result[comicID] = metrics
                }

                if nextComicIndex < comics.count {
                    let comic = comics[nextComicIndex]
                    nextComicIndex += 1
                    group.addTask {
                        await Self.canonicalMetrics(for: comic, using: client)
                    }
                }
            }

            return result
        }
    }

    private nonisolated static func canonicalMetrics(
        for comic: Comic,
        using client: any APIClientProtocol
    ) async -> (String, ComicCanonicalMetrics?) {
        guard !Task.isCancelled else { return (comic.id, nil) }

        do {
            let response: APIResponse<ComicDetailData> = try await client.send(.comicDetail(id: comic.id))
            try Task.checkCancellation()
            guard let detail = response.data?.comic else {
                return (comic.id, nil)
            }

            return (
                comic.id,
                ComicCanonicalMetrics(
                    totalViews: detail.totalViews ?? detail.viewsCount,
                    totalLikes: detail.totalLikes ?? detail.likesCount
                )
            )
        } catch {
            return (comic.id, nil)
        }
    }

    private func saveNavigationState() {
        let state = ComicListNavigationState(
            currentPage: max(pager.currentPage, 1),
            sortModeRawValue: sortMode.rawValue,
            anchorComicID: pendingRestoreComicID
        )
        navigationStateStore.saveComicListState(state, for: query.restorationKey)
    }
}

private nonisolated struct ComicCanonicalMetrics: Sendable {
    let totalViews: Int?
    let totalLikes: Int?
}
