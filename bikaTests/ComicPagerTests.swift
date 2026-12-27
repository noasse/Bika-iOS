import XCTest
@testable import bika

@MainActor
final class ComicPagerTests: XCTestCase {
    func testAddsPagesAtBothEnds() async {
        let pager = makePager()

        await pager.load(5)
        await pager.loadNext()
        await pager.loadPrevious()

        XCTAssertEqual(pager.pages.map(\.number), [4, 5, 6])
        XCTAssertEqual(pager.comics.map(\.id), ["comic-4", "comic-5", "comic-6"])
        XCTAssertEqual(pager.currentPage, 5)
    }

    func testStopsAtTheLastPage() async {
        let pager = makePager(totalPages: 2)

        await pager.load(1)
        await pager.loadNext()
        await pager.loadNext()

        XCTAssertEqual(pager.pages.map(\.number), [1, 2])
        XCTAssertFalse(pager.hasNext)
    }

    func testListsAComicOnlyOnceWhenPagesShift() async {
        let pager = makePager { page in
            page == 1 ? ["a", "b"] : ["b", "c"]
        }

        await pager.load(1)
        await pager.loadNext()

        XCTAssertEqual(pager.comics.map(\.id), ["a", "b", "c"])
    }

    func testKeepsWhatIsThereWhenTheNextPageFailsAndTriesAgain() async {
        let pager = makePager()
        let working = pager.fetch
        await pager.load(1)

        pager.fetch = { _ in throw URLError(.timedOut) }
        await pager.loadNext()
        XCTAssertEqual(pager.pages.map(\.number), [1])
        XCTAssertNotNil(pager.nextErrorMessage)
        XCTAssertNil(pager.errorMessage)

        let arrived = await pager.reach(2)
        XCTAssertFalse(arrived)
        XCTAssertNotNil(pager.errorMessage)

        pager.fetch = working
        await pager.loadNext()
        XCTAssertEqual(pager.pages.map(\.number), [1, 2])
        XCTAssertNil(pager.nextErrorMessage)
    }

    func testKeepsTheListWhenAJumpFails() async {
        let pager = makePager()
        await pager.load(1)
        pager.fetch = { _ in throw URLError(.timedOut) }

        let arrived = await pager.jump(to: 9)

        XCTAssertFalse(arrived)
        XCTAssertEqual(pager.pages.map(\.number), [1])
        XCTAssertNotNil(pager.errorMessage)
        XCTAssertNil(pager.returnPage)
    }

    func testJumpStartsOverAndCanBeUndone() async {
        let pager = makePager()
        await pager.load(2)

        let arrived = await pager.jump(to: 9)
        XCTAssertTrue(arrived)
        XCTAssertEqual(pager.pages.map(\.number), [9])
        XCTAssertEqual(pager.returnPage, 2)

        let page = await pager.goBack()
        XCTAssertEqual(page, 2)
        XCTAssertEqual(pager.currentPage, 2)
        XCTAssertNil(pager.returnPage)
    }

    func testGoesToTheLastPageWhenTheListHasBecomeShorter() async {
        let pager = makePager(totalPages: 3) { $0 <= 3 ? ["comic-\($0)"] : [] }

        await pager.load(20)

        XCTAssertEqual(pager.pages.map(\.number), [3])
    }

    func testMostVisiblePage() {
        let frames = [
            1: CGRect(x: 0, y: -900, width: 300, height: 1000),
            2: CGRect(x: 0, y: 110, width: 300, height: 1000),
        ]

        XCTAssertEqual(ComicPager.mostVisiblePage(frames: frames, viewportHeight: 600), 2)
        XCTAssertEqual(ComicPager.mostVisiblePage(frames: frames, viewportHeight: 150), 1)
        XCTAssertNil(ComicPager.mostVisiblePage(frames: [:], viewportHeight: 600))
    }

    func testPageInViewAtTheEndsOfTheList() {
        // A long page between two short ones.
        let frames = [2: CGRect(x: 0, y: 0, width: 300, height: 600)]
        func page(isAtStart: Bool, isAtEnd: Bool) -> Int? {
            ComicPager.pageInView(
                frames: frames, viewportHeight: 600, first: 1, last: 3,
                isAtStart: isAtStart, isAtEnd: isAtEnd
            )
        }

        XCTAssertEqual(page(isAtStart: true, isAtEnd: false), 1)
        XCTAssertEqual(page(isAtStart: false, isAtEnd: false), 2)
        XCTAssertEqual(page(isAtStart: false, isAtEnd: true), 3)
        // All of it fits.
        XCTAssertEqual(page(isAtStart: true, isAtEnd: true), 1)
    }

    private func makePager(
        totalPages: Int = 12,
        ids: @escaping (Int) -> [String] = { ["comic-\($0)"] }
    ) -> ComicPager {
        let pager = ComicPager()
        pager.fetch = { page in
            let docs = ids(page).map { ["_id": $0, "title": $0] }
            let payload: [String: Any] = [
                "docs": docs, "total": totalPages, "limit": 1, "page": page, "pages": totalPages,
            ]
            return try JSONDecoder().decode(
                PaginatedResponse<Comic>.self,
                from: JSONSerialization.data(withJSONObject: payload)
            )
        }
        return pager
    }
}
