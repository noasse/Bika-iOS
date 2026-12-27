import Foundation

/// What the signed-in account searched for lately, newest first. Kept on this device only.
@MainActor
@Observable
final class SearchHistoryStore {
    static let shared = SearchHistoryStore()
    static let limit = 12

    private let keyValueStore: any KeyValueStore
    private let accountSessionStore: AccountSessionStore
    private let keyPrefix = "searchHistory.account."
    /// The store is not observable; views reading the keywords depend on this instead.
    private var revision = 0

    init(
        keyValueStore: any KeyValueStore = AppDependencies.shared.keyValueStore,
        accountSessionStore: AccountSessionStore? = nil
    ) {
        self.keyValueStore = keyValueStore
        self.accountSessionStore = accountSessionStore ?? .shared
    }

    var keywords: [String] {
        _ = revision
        return key.flatMap(keyValueStore.stringArray(forKey:)) ?? []
    }

    func record(_ keyword: String) {
        let keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        save([keyword] + keywords.filter { $0.caseInsensitiveCompare(keyword) != .orderedSame })
    }

    func remove(_ keyword: String) {
        save(keywords.filter { $0 != keyword })
    }

    func clear() {
        save([])
    }

    private var key: String? {
        accountSessionStore.currentScope.map { keyPrefix + $0.rawValue }
    }

    private func save(_ keywords: [String]) {
        guard let key else { return }
        keyValueStore.set(Array(keywords.prefix(Self.limit)), forKey: key)
        revision += 1
    }
}
