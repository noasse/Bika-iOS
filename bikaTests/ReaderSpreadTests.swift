import XCTest
@testable import bika

@MainActor
final class ReaderSpreadTests: XCTestCase {
    // MARK: - Pairing pages

    func testCoverStandsAloneAndTheRestPairUp() {
        let layout = ReaderSpreadLayout(pageCount: 6, isDouble: true)
        XCTAssertEqual(layout.spreads, [0..<1, 1..<3, 3..<5, 5..<6])
    }

    func testPagesPairFromTheFirstWhenThereIsNoCover() {
        let layout = ReaderSpreadLayout(pageCount: 4, isDouble: true, firstPageAlone: false)
        XCTAssertEqual(layout.spreads, [0..<2, 2..<4])
    }

    func testPairingStartsOverAfterAPageThatStandsAlone() {
        let layout = ReaderSpreadLayout(pageCount: 8, isDouble: true, standsAlone: { $0 == 4 })
        XCTAssertEqual(layout.spreads, [0..<1, 1..<3, 3..<4, 4..<5, 5..<7, 7..<8])
    }

    func testSinglePagesAndAnEmptyChapter() {
        XCTAssertEqual(ReaderSpreadLayout(pageCount: 3, isDouble: false).spreads, [0..<1, 1..<2, 2..<3])
        XCTAssertEqual(ReaderSpreadLayout(pageCount: 0, isDouble: true).spreads, [])
    }

    func testEveryPageIsFoundInItsSpread() {
        let layout = ReaderSpreadLayout(pageCount: 21, isDouble: true, standsAlone: { $0 == 9 })
        for page in 0..<21 {
            let index = layout.spreadIndex(containing: page)
            XCTAssertEqual(index, layout.spreads.firstIndex { $0.contains(page) })
            XCTAssertTrue(layout.spread(containing: page).contains(page))
        }
        XCTAssertNil(layout.spreadIndex(containing: 21))
        XCTAssertEqual(layout.spread(containing: 21), 21..<22)
    }

    func testOnlyWideWindowsShowTwoPages() {
        XCTAssertTrue(ReaderSpreadLayout.canShowTwoPages(in: CGSize(width: 951, height: 669)))
        XCTAssertFalse(ReaderSpreadLayout.canShowTwoPages(in: CGSize(width: 669, height: 951)))
        XCTAssertFalse(ReaderSpreadLayout.canShowTwoPages(in: CGSize(width: 678, height: 466)))
        XCTAssertFalse(ReaderSpreadLayout.canShowTwoPages(in: CGSize(width: 402, height: 874)))
    }

    func testWideScansAndLongStripsStandAlone() {
        XCTAssertTrue(ReaderSpreadLayout.standsAlone(aspectRatio: 0.7))
        XCTAssertTrue(ReaderSpreadLayout.standsAlone(aspectRatio: 6))
        XCTAssertFalse(ReaderSpreadLayout.standsAlone(aspectRatio: 1.4))
        XCTAssertFalse(ReaderSpreadLayout.standsAlone(aspectRatio: nil))
    }

    // MARK: - Settings

    func testPagingSettingsDefaultAndPersist() {
        let store = InMemoryKeyValueStore()
        XCTAssertEqual(ReaderPagingSettings.load(from: store), ReaderPagingSettings())
        let changed = ReaderPagingSettings(showsTwoPages: false, firstPageAlone: false, readsRightToLeft: true)
        changed.save(to: store)
        XCTAssertEqual(ReaderPagingSettings.load(from: store), changed)
    }

    // MARK: - Crease

    private let openSize = CGSize(width: 951, height: 669)
    private let bookFold = ReaderFold(frame: CGRect(x: 455.5, y: 0, width: 40, height: 669))

    private func insets(_ page: Int, _ spread: Range<Int>, isDouble: Bool = true, isWide: Bool = false) -> ReaderFold.Insets {
        ReaderFold.insets(for: page, in: spread, isDouble: isDouble, isWide: isWide, fold: bookFold, viewportSize: openSize)
    }

    func testFacingPagesStopAtTheCrease() {
        XCTAssertEqual(insets(1, 1..<3), .init(trailing: 20))
        XCTAssertEqual(insets(2, 1..<3), .init(leading: 20))
    }

    func testAPageAloneTakesOneSideOfTheCrease() {
        XCTAssertEqual(insets(0, 0..<1), .init(leading: 495.5))
        XCTAssertEqual(insets(5, 5..<6), .init(trailing: 495.5))
        XCTAssertEqual(insets(0, 0..<1, isDouble: false), .init(trailing: 495.5))
        XCTAssertEqual(insets(3, 3..<4, isWide: true), .init())
    }

    func testStandingLikeALaptopThePageTakesTheUpperHalf() {
        let fold = ReaderFold(frame: CGRect(x: 0, y: 455.5, width: 669, height: 40))
        XCTAssertEqual(
            ReaderFold.insets(for: 3, in: 3..<4, isDouble: false, isWide: false, fold: fold, viewportSize: CGSize(width: 669, height: 951)),
            .init(bottom: 495.5)
        )
    }

    func testNothingIsAvoidedWithoutACrease() {
        XCTAssertEqual(
            ReaderFold.insets(for: 1, in: 1..<3, isDouble: true, isWide: false, fold: nil, viewportSize: openSize),
            .init()
        )
    }

    // MARK: - Where a page sits

    func testFacingPagesMeetAtTheSpine() {
        let scrollView = ZoomingImageScrollView(frame: CGRect(x: 0, y: 0, width: 475, height: 600))
        scrollView.fitsWholePage = true
        scrollView.setImage(UIGraphicsImageRenderer(size: CGSize(width: 100, height: 150)).image { _ in }, layoutAspectRatio: 1.5)
        scrollView.horizontalPlacement = .right
        scrollView.layoutIfNeeded()
        XCTAssertEqual(scrollView.readerImageView.frame.maxX, 475, accuracy: 0.01)
        scrollView.horizontalPlacement = .left
        scrollView.layoutIfNeeded()
        XCTAssertEqual(scrollView.readerImageView.frame.minX, 0, accuracy: 0.01)
    }
}
