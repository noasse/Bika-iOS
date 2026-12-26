import XCTest
@testable import bika

@MainActor
final class ReaderExperienceTests: XCTestCase {
    // MARK: - Following the slider

    func testScrubbingRestsOnEachScreenAndMovesBetweenThem() {
        // Cover, 2–3, 4–5, 6.
        let layout = ReaderSpreadLayout(pageCount: 6, isDouble: true)
        XCTAssertEqual(layout.scrubPosition(atPage: 0), 0)
        XCTAssertEqual(layout.scrubPosition(atPage: 0.5), 0.5, accuracy: 0.001)
        XCTAssertEqual(layout.scrubPosition(atPage: 1), 1)
        XCTAssertEqual(layout.scrubPosition(atPage: 1.5), 1)
        XCTAssertEqual(layout.scrubPosition(atPage: 2), 1)
        XCTAssertEqual(layout.scrubPosition(atPage: 2.5), 1.5, accuracy: 0.001)
        XCTAssertEqual(layout.scrubPosition(atPage: 5), 3)
        XCTAssertEqual(layout.scrubPosition(atPage: 99), 3)
        XCTAssertEqual(ReaderSpreadLayout(pageCount: 0, isDouble: false).scrubPosition(atPage: 1), 0)
    }

    func testScrubbingNeverGoesBackwardsWhileTheFingerGoesOn() {
        for isDouble in [false, true] {
            let layout = ReaderSpreadLayout(pageCount: 12, isDouble: isDouble) { $0 == 5 }
            let positions = stride(from: 0.0, through: 11, by: 0.05).map { layout.scrubPosition(atPage: $0) }
            XCTAssertTrue(zip(positions, positions.dropFirst()).allSatisfy { $0 <= $1 })
        }
    }

    func testPagesCloseInOnTheFingerWithoutFallingBehind() {
        var position: CGFloat = 0
        for _ in 0..<12 { position = ReaderScrubber.position(from: position, to: 1, elapsed: 1.0 / 60) }
        XCTAssertGreaterThan(position, 0.95, "within 0.2 s")
        XCTAssertLessThanOrEqual(position, 1)

        XCTAssertGreaterThan(ReaderScrubber.position(from: 0, to: 100, elapsed: 1.0 / 60), 98)
        XCTAssertLessThan(ReaderScrubber.position(from: 100, to: 0, elapsed: 1.0 / 60), 2)
        XCTAssertEqual(ReaderScrubber.position(from: 0.9999, to: 1, elapsed: 1.0 / 60), 1)
    }

    // MARK: - The scroll indicator

    func testOnlyADragOfTheScrollIndicatorCounts() {
        func isDrag(from x: CGFloat, by translation: CGFloat, scrolled: CGFloat) -> Bool {
            ReaderScrollIndicatorDrag.isIndicatorDrag(startX: x, width: 402, translation: translation, scrolled: scrolled)
        }
        XCTAssertTrue(isDrag(from: 397, by: 40, scrolled: 300))
        XCTAssertTrue(isDrag(from: 397, by: -40, scrolled: -300))
        XCTAssertFalse(isDrag(from: 397, by: -40, scrolled: 40), "scrolling the page from its edge")
        XCTAssertFalse(isDrag(from: 200, by: 40, scrolled: 300), "away from the edge")
        XCTAssertFalse(isDrag(from: 397, by: 0, scrolled: 0))
    }

    func testTheCounterNamesThePageTakingUpMostOfTheScreen() {
        let anchor = ReaderScrollAnchor()
        anchor.start(viewportWidth: 400)
        func named(top page: Int, hidden: CGFloat, heights: [CGFloat], viewport: CGFloat = 800) -> Int {
            anchor.record(pageIndex: page, frame: CGRect(x: 0, y: -hidden, width: 400, height: heights[page]))
            return anchor.mostVisiblePage(viewportHeight: viewport, pageCount: heights.count) { heights[$0] }
        }
        let tall: [CGFloat] = [600, 600, 600]
        XCTAssertEqual(named(top: 0, hidden: 0, heights: tall), 0)
        XCTAssertEqual(named(top: 0, hidden: 150, heights: tall), 0)
        XCTAssertEqual(named(top: 0, hidden: 250, heights: tall), 1)
        XCTAssertEqual(anchor.pageIndex, 0, "reading still resumes from the page at the top")

        // One after a strip and a short page; equals; a page longer than the screen; the last.
        XCTAssertEqual(named(top: 0, hidden: 550, heights: [600, 100, 900]), 2)
        XCTAssertEqual(named(top: 0, hidden: 0, heights: [300, 300, 300]), 0)
        XCTAssertEqual(named(top: 0, hidden: 1500, heights: [3000, 600]), 0)
        XCTAssertEqual(named(top: 2, hidden: 500, heights: tall), 2)
    }

    func testTurningBackStartsFromTheNamedPage() {
        let anchor = ReaderScrollAnchor()
        anchor.start(viewportWidth: 400)
        // Page 5 named, a strip of page 4 above it.
        anchor.record(pageIndex: 4, frame: CGRect(x: 0, y: -500, width: 400, height: 600))
        XCTAssertEqual(anchor.page(before: 5), 4)
        // Named and at the top.
        anchor.moveToTop(ofPage: 5)
        XCTAssertEqual(anchor.page(before: 5), 4)
        // A short page at the top with a taller one named: back goes past it, not nowhere.
        anchor.moveToTop(ofPage: 4)
        XCTAssertEqual(anchor.page(before: 5), 3)
        // Two short pages above the named one.
        XCTAssertEqual(anchor.page(before: 6), 5)
    }

    // MARK: - The top row

    func testTopRowSharesALineOnlyWithAStatusBarInTheCorner() throws {
        let upright = CGSize(width: 669, height: 951)
        let placement = try XCTUnwrap(ReaderTopRowPlacement(
            occlusions: [CGRect(x: 525, y: 0, width: 144, height: 82)],
            viewportSize: upright
        ))
        XCTAssertEqual(placement.trailing, 144)
        XCTAssertLessThan(placement.top + ReaderTopRowPlacement.rowHeight, 82)

        // Down the side, or across the middle.
        XCTAssertNil(ReaderTopRowPlacement(
            occlusions: [CGRect(x: 867, y: 0, width: 84, height: 124)],
            viewportSize: CGSize(width: 951, height: 669)
        ))
        XCTAssertNil(ReaderTopRowPlacement(
            occlusions: [CGRect(x: 138, y: 14, width: 126, height: 37)],
            viewportSize: CGSize(width: 402, height: 874)
        ))
        XCTAssertNil(ReaderTopRowPlacement(occlusions: [], viewportSize: upright))
    }

    // MARK: - Where reading starts

    private let episodes = (1...3).map { Episode(id: "e\($0)", title: "第\($0)话", order: $0, updated_at: nil) }

    func testReadingStartsAtTheFirstChapterThenWhereItWasLeft() throws {
        let new = try XCTUnwrap(ReadingStart(episodes: episodes, progress: nil, readOrders: []))
        XCTAssertTrue(new.isNew)
        XCTAssertEqual(new.episodeIndex, 0)

        let midway = ReadingProgressManager.Progress(episodeOrder: 2, episodeTitle: "第2话", pageIndex: 4)
        let resumed = try XCTUnwrap(ReadingStart(episodes: episodes, progress: midway, readOrders: [1]))
        XCTAssertFalse(resumed.isNew)
        XCTAssertEqual(resumed.episodeIndex, 1)
        XCTAssertEqual(resumed.pageIndex, 4)

        XCTAssertNil(ReadingStart(episodes: [], progress: midway, readOrders: []))
    }

    func testReadingGoesOnToTheNextChapterAfterOneReadToTheEnd() throws {
        let finished = ReadingProgressManager.Progress(episodeOrder: 2, episodeTitle: "第2话", pageIndex: 11)
        let next = try XCTUnwrap(ReadingStart(episodes: episodes, progress: finished, readOrders: [1, 2]))
        XCTAssertEqual(next.episodeIndex, 2)
        XCTAssertEqual(next.pageIndex, 0)

        let last = ReadingProgressManager.Progress(episodeOrder: 3, episodeTitle: "第3话", pageIndex: 11)
        let stays = try XCTUnwrap(ReadingStart(episodes: episodes, progress: last, readOrders: [1, 2, 3]))
        XCTAssertEqual(stays.episodeIndex, 2)
        XCTAssertEqual(stays.pageIndex, 11)
    }

    // MARK: - Chapters read, and searches

    func testChaptersReadAreKeptPerAccountAndRemovedWithTheHistory() throws {
        let store = InMemoryKeyValueStore()
        let session = AccountSessionStore(keyValueStore: store)
        let manager = ReadingProgressManager(keyValueStore: store, accountSessionStore: session)
        manager.markRead(comicId: "c", episodeOrder: 1)
        XCTAssertEqual(manager.readEpisodeOrders(comicId: "c"), [], "signed out")

        _ = try session.activate(userID: "a")
        manager.markRead(comicId: "c", episodeOrder: 2)
        manager.markRead(comicId: "c", episodeOrder: 1)
        manager.markRead(comicId: "d", episodeOrder: 5)
        XCTAssertEqual(manager.readEpisodeOrders(comicId: "c"), [1, 2])

        _ = try session.activate(userID: "b")
        XCTAssertEqual(manager.readEpisodeOrders(comicId: "c"), [])

        _ = try session.activate(userID: "a")
        manager.remove(comicId: "c")
        XCTAssertEqual(manager.readEpisodeOrders(comicId: "c"), [])
        manager.removeAllForCurrentAccount()
        XCTAssertEqual(manager.readEpisodeOrders(comicId: "d"), [])
    }

    func testSearchHistoryKeepsTheLatestOncePerAccount() throws {
        let store = InMemoryKeyValueStore()
        let session = AccountSessionStore(keyValueStore: store)
        _ = try session.activate(userID: "a")
        let history = SearchHistoryStore(keyValueStore: store, accountSessionStore: session)

        for keyword in ["Alpha", "  ", "beta", "alpha "] { history.record(keyword) }
        XCTAssertEqual(history.keywords, ["alpha", "beta"])

        for index in 0..<20 { history.record("k\(index)") }
        XCTAssertEqual(history.keywords.count, SearchHistoryStore.limit)
        XCTAssertEqual(history.keywords.first, "k19")
        history.remove("k19")
        XCTAssertEqual(history.keywords.first, "k18")

        _ = try session.activate(userID: "b")
        XCTAssertEqual(history.keywords, [])
        _ = try session.activate(userID: "a")
        history.clear()
        XCTAssertEqual(history.keywords, [])
    }
}
