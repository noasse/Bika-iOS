import SwiftUI

@Observable
final class SearchViewModel {
    let pager = ComicPager()
    var keyword = ""
    var activeKeyword = ""
    var hasSearched = false
    var sortMode: SortMode = .defaultSort

    private let client: any APIClientProtocol
    private let keyValueStore: any KeyValueStore
    /// Raised by every search and by `reset`: the requests still to be made for the other
    /// spellings of an old keyword are no longer wanted.
    private var searchID = 0
    private var activeSearchKeywords: [String] = []

    init(
        client: any APIClientProtocol = APIClient.shared,
        keyValueStore: any KeyValueStore = AppDependencies.shared.keyValueStore
    ) {
        self.client = client
        self.keyValueStore = keyValueStore
        pager.fetch = { [weak self] page in
            guard let self, !activeKeyword.isEmpty else { return nil }
            return try await loadExpandedSearchPage(
                keywords: activeSearchKeywords.isEmpty ? [activeKeyword] : activeSearchKeywords,
                page: page,
                sort: sortMode,
                searchID: searchID
            )
        }
    }

    func search() async {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        keyword = trimmed
        activeKeyword = trimmed
        activeSearchKeywords = SearchKeywordExpander.keywords(for: trimmed)
        hasSearched = true
        searchID += 1
        pager.reset()
        await pager.load(max(keyValueStore.integer(forKey: "lastPage_search_\(activeKeyword)"), 1))
    }

    func changeSort(_ mode: SortMode) async {
        guard mode != sortMode else { return }
        sortMode = mode
        searchID += 1
        pager.reset()
        await pager.load(1)
    }

    func reset() {
        searchID += 1
        pager.reset()
        keyword = ""
        activeKeyword = ""
        activeSearchKeywords = []
        hasSearched = false
        sortMode = .defaultSort
    }

    func persistPage() {
        guard pager.currentPage > 0, !activeKeyword.isEmpty else { return }
        keyValueStore.set(pager.currentPage, forKey: "lastPage_search_\(activeKeyword)")
    }

    private func loadExpandedSearchPage(
        keywords: [String],
        page: Int,
        sort: SortMode,
        searchID: Int
    ) async throws -> PaginatedResponse<Comic>? {
        var loadedPages: [PaginatedResponse<Comic>] = []
        var firstError: Error?

        for keyword in keywords {
            guard searchID == self.searchID, !Task.isCancelled else { return nil }
            do {
                let response: APIResponse<ComicsData> = try await client.send(
                    .search(keyword: keyword, page: page, sort: sort)
                )
                guard searchID == self.searchID, !Task.isCancelled else { return nil }
                if let page = response.data?.comics {
                    loadedPages.append(page)
                }
            } catch {
                guard searchID == self.searchID, !Task.isCancelled else { return nil }
                if firstError == nil {
                    firstError = error
                }
            }
        }

        if loadedPages.isEmpty, let firstError {
            throw firstError
        }

        return SearchResultMerger.mergedPage(from: loadedPages)
    }
}
