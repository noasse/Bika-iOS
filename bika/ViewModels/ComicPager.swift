import SwiftUI

/// The pages of a long list of comics, one after another: more are added at either end as they
/// are reached, and choosing a page further away starts over from it.
@MainActor
@Observable
final class ComicPager {
    struct Page: Identifiable {
        let number: Int
        fileprivate(set) var comics: [Comic]

        var id: Int { number }
    }

    private(set) var pages: [Page] = []
    private(set) var totalPages = 1
    /// The page being looked at; zero before anything is loaded.
    var currentPage = 0
    /// Where the reader was before choosing another page.
    private(set) var returnPage: Int?

    /// Starting over, as opposed to adding at an end.
    private(set) var isLoading = false
    private(set) var isLoadingNext = false
    private(set) var isLoadingPrevious = false
    var errorMessage: String?
    private(set) var nextErrorMessage: String?

    /// `nil` when the server has nothing to say about the page.
    @ObservationIgnored var fetch: ((Int) async throws -> PaginatedResponse<Comic>?)?
    /// Fills in what the list itself does not carry, once a page is on screen.
    @ObservationIgnored var complete: (([Comic]) async -> [Comic])?

    /// Raised by starting over: whatever was still on its way belongs to the old list.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var completions: [Task<Void, Never>] = []
    @ObservationIgnored private var requestedPage = 1

    var comics: [Comic] { pages.flatMap(\.comics) }
    var hasPrevious: Bool { (pages.first?.number ?? 1) > 1 }
    var hasNext: Bool { pages.last.map { $0.number < totalPages } ?? false }

    func contains(_ page: Int) -> Bool {
        pages.contains { $0.number == page }
    }

    // MARK: - Loading

    /// Starts over from a page. The old pages stay until it is there, and if it never is.
    func load(_ page: Int) async {
        guard page >= 1, let fetch else { return }
        startOver()
        let generation = generation
        requestedPage = page
        isLoading = true
        defer { if generation == self.generation { isLoading = false } }

        do {
            let response = try await fetch(page)
            guard generation == self.generation, !Task.isCancelled else { return }
            let number = max(response?.page ?? page, 1)
            let comics = response?.docs ?? []
            let total = max(response?.pages ?? 1, 1)
            // Remembered from when the list was longer.
            if comics.isEmpty, number > total { return await load(total) }

            pages = [Page(number: number, comics: comics)]
            totalPages = max(total, number)
            currentPage = number
            isLoading = false
            await completePage(number, generation: generation)
        } catch {
            guard generation == self.generation, !Self.isCancellation(error) else { return }
            errorMessage = error.localizedDescription
        }
    }

    func retry() async {
        await load(requestedPage)
    }

    func loadNext() async {
        guard hasNext, !isLoading, !isLoadingNext, let last = pages.last?.number, let fetch else { return }
        let generation = generation
        isLoadingNext = true
        nextErrorMessage = nil

        do {
            let response = try await fetch(last + 1)
            guard generation == self.generation else { return }
            isLoadingNext = false
            pages.append(newPage(last + 1, from: response))
            totalPages = max(response?.pages ?? last + 1, last + 1)
            await completePage(last + 1, generation: generation)
        } catch {
            guard generation == self.generation else { return }
            isLoadingNext = false
            if !Self.isCancellation(error) { nextErrorMessage = error.localizedDescription }
        }
    }

    func loadPrevious() async {
        guard hasPrevious, !isLoading, !isLoadingPrevious, let first = pages.first?.number, let fetch else { return }
        let generation = generation
        isLoadingPrevious = true

        do {
            let response = try await fetch(first - 1)
            guard generation == self.generation else { return }
            isLoadingPrevious = false
            pages.insert(newPage(first - 1, from: response), at: 0)
            await completePage(first - 1, generation: generation)
        } catch {
            guard generation == self.generation else { return }
            isLoadingPrevious = false
            if !Self.isCancellation(error) { errorMessage = error.localizedDescription }
        }
    }

    /// Forgets everything, as for another order or another search.
    func reset() {
        startOver()
        isLoading = false
        pages = []
        totalPages = 1
        currentPage = 0
        returnPage = nil
        requestedPage = 1
    }

    // MARK: - Getting around

    /// Makes sure a page is there to be scrolled to.
    /// - Returns: whether it is.
    func reach(_ page: Int) async -> Bool {
        guard (1...max(totalPages, 1)).contains(page) else { return false }
        if contains(page) { return true }
        if page == pages.last.map({ $0.number + 1 }) {
            await loadNext()
            // Asked for by hand, so said where it can be seen, not only at the end of the list.
            if !contains(page), let nextErrorMessage { errorMessage = nextErrorMessage }
        } else if page == pages.first.map({ $0.number - 1 }) {
            await loadPrevious()
        } else {
            await load(page)
        }
        return contains(page)
    }

    /// Goes to a page the reader picked, remembering the one left behind.
    func jump(to page: Int) async -> Bool {
        let origin = currentPage
        guard page != origin, await reach(page) else { return false }
        returnPage = origin
        return true
    }

    /// Undoes a jump.
    func goBack() async -> Int? {
        guard let page = returnPage, await reach(page) else { return nil }
        returnPage = nil
        return page
    }

    /// The page being looked at, given where the loaded ones are in the viewport. Short ones at
    /// either end never fill most of it, but there they are where one is. Where everything
    /// fits, that is the first: the list opens again from it, and would leave out the others.
    nonisolated static func pageInView(
        frames: [Int: CGRect],
        viewportHeight: CGFloat,
        first: Int,
        last: Int,
        isAtStart: Bool,
        isAtEnd: Bool
    ) -> Int? {
        if isAtStart { return first }
        if isAtEnd { return last }
        return mostVisiblePage(frames: frames, viewportHeight: viewportHeight)
    }

    /// The page most of the viewport shows; of several equally visible, the first.
    nonisolated static func mostVisiblePage(frames: [Int: CGRect], viewportHeight: CGFloat) -> Int? {
        var best: (page: Int, height: CGFloat)?
        for (page, frame) in frames.sorted(by: { $0.key < $1.key }) {
            let visible = min(frame.maxY, viewportHeight) - max(frame.minY, 0)
            if visible > (best?.height ?? 0) + 0.5 { best = (page, visible) }
        }
        return best?.page
    }

    // MARK: - Private

    private func startOver() {
        generation += 1
        completions.forEach { $0.cancel() }
        completions = []
        isLoadingNext = false
        isLoadingPrevious = false
        errorMessage = nil
        nextErrorMessage = nil
    }

    /// Without the comics already listed: the pages shift while the list is being read.
    private func newPage(_ number: Int, from response: PaginatedResponse<Comic>?) -> Page {
        let known = Set(comics.map(\.id))
        return Page(number: number, comics: (response?.docs ?? []).filter { !known.contains($0.id) })
    }

    private func completePage(_ number: Int, generation: Int) async {
        guard let complete, let comics = pages.first(where: { $0.number == number })?.comics, !comics.isEmpty else { return }
        // One page at a time, so that scrolling fast does not multiply the requests.
        let previous = completions.last
        let task = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            let completed = await complete(comics)
            guard !Task.isCancelled, generation == self.generation,
                  let index = pages.firstIndex(where: { $0.number == number }) else { return }
            pages[index].comics = completed
        }
        completions.append(task)
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private nonisolated static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }
}
