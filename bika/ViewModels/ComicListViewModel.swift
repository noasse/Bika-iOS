import SwiftUI

@Observable
final class ComicListViewModel {
    let pager = ComicPager()
    var sortMode: SortMode = .defaultSort
    var pendingRestoreComicID: String?

    let category: String
    private let keyValueStore: any KeyValueStore
    private let navigationStateStore: NavigationStateStore
    private let storageKey: String
    private let restorationKey: String
    private var initialPage: Int

    init(
        category: String,
        client: any APIClientProtocol = APIClient.shared,
        keyValueStore: any KeyValueStore = AppDependencies.shared.keyValueStore,
        navigationStateStore: NavigationStateStore = .shared
    ) {
        self.category = category
        storageKey = "lastPage_category_\(category)"
        self.keyValueStore = keyValueStore
        self.navigationStateStore = navigationStateStore
        restorationKey = "comicList_\(category)"
        initialPage = max(keyValueStore.integer(forKey: storageKey), 1)

        if let savedState = navigationStateStore.comicListState(for: restorationKey) {
            sortMode = SortMode(rawValue: savedState.sortModeRawValue) ?? .defaultSort
            initialPage = max(savedState.currentPage, 1)
            pendingRestoreComicID = savedState.anchorComicID
        }

        pager.fetch = { [weak self] page in
            guard let self else { return nil }
            let response: APIResponse<ComicsData> = try await client.send(
                .comics(category: category, page: page, sort: sortMode)
            )
            return response.data?.comics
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
        keyValueStore.set(pager.currentPage, forKey: storageKey)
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

    private func saveNavigationState() {
        let state = ComicListNavigationState(
            currentPage: max(pager.currentPage, 1),
            sortModeRawValue: sortMode.rawValue,
            anchorComicID: pendingRestoreComicID
        )
        navigationStateStore.saveComicListState(state, for: restorationKey)
    }
}
