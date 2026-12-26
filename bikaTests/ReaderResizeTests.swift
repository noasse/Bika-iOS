import SwiftUI
import UIKit
import XCTest
@testable import bika

/// What the reader keeps when its window changes size: a foldable opening or closing, a
/// rotation, Split View.
@MainActor
final class ReaderResizeTests: XCTestCase {
    // MARK: - Scroll anchor

    func testAnchorRecordsThePageAtTheTopAndHowFarIntoItTheReaderIs() {
        let anchor = ReaderScrollAnchor()
        anchor.start(viewportWidth: 400)

        anchor.record(pageIndex: 2, frame: CGRect(x: 0, y: -150, width: 400, height: 600))
        // Below the top of the viewport, and scrolled past it: neither is where the reader is.
        anchor.record(pageIndex: 3, frame: CGRect(x: 0, y: 450, width: 400, height: 600))
        anchor.record(pageIndex: 1, frame: CGRect(x: 0, y: -750, width: 400, height: 600))

        XCTAssertEqual(anchor.pageIndex, 2)
        XCTAssertEqual(anchor.fraction, 0.25, accuracy: 0.001)
    }

    func testAnchorIgnoresRowsLaidOutAtAnotherWidthUntilRestored() {
        let anchor = ReaderScrollAnchor()
        anchor.start(viewportWidth: 400)
        anchor.record(pageIndex: 2, frame: CGRect(x: 0, y: -150, width: 400, height: 600))

        // Rows can report their new size before the reader notices the resize.
        anchor.record(pageIndex: 1, frame: CGRect(x: 0, y: -10, width: 800, height: 1200))
        anchor.beginRestoring()
        anchor.record(pageIndex: 0, frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        XCTAssertEqual(anchor.pageIndex, 2)

        anchor.start(viewportWidth: 800)
        anchor.record(pageIndex: 4, frame: CGRect(x: 0, y: -600, width: 800, height: 1200))
        XCTAssertEqual(anchor.pageIndex, 4)
        XCTAssertEqual(anchor.fraction, 0.5, accuracy: 0.001)
    }

    func testScrollAnchorPutsTheRecordedPointAtTheTopOfTheViewport() {
        // scrollTo aligns minY + a * page with a * viewport.
        for (page, viewport) in [(1_343.0, 669.0), (658.0, 951.0)] as [(CGFloat, CGFloat)] {
            let anchor = ReaderScrollAnchor.scrollAnchor(fraction: 0.4, pageHeight: page, viewportHeight: viewport)
            XCTAssertEqual(anchor.y * (viewport - page), -0.4 * page, accuracy: 0.01)
        }
    }

    func testScrollAnchorFallsBackToThePageTopWhenThePageIsAsTallAsTheViewport() {
        XCTAssertEqual(
            ReaderScrollAnchor.scrollAnchor(fraction: 0.4, pageHeight: 800, viewportHeight: 800),
            .top
        )
    }

    // MARK: - Fitting the page

    func testPagedReaderShowsTheWholePageInAWideWindow() throws {
        let scrollView = ZoomingImageScrollView(frame: CGRect(x: 0, y: 0, width: 951, height: 669))
        scrollView.fitsWholePage = true
        scrollView.setImage(makeImage(width: 200, height: 300), layoutAspectRatio: 1.5)
        scrollView.layoutIfNeeded()

        XCTAssertEqual(scrollView.readerImageView.frame.height, 669, accuracy: 0.01)
        XCTAssertEqual(scrollView.readerImageView.frame.width, 446, accuracy: 0.01)
        XCTAssertEqual(scrollView.readerImageView.frame.midX, 475.5, accuracy: 0.01)
        XCTAssertFalse(scrollView.panGestureRecognizer.isEnabled)
    }

    func testPagedReaderStillFillsTheWidthOfAPhone() {
        let scrollView = ZoomingImageScrollView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        scrollView.fitsWholePage = true
        scrollView.setImage(makeImage(width: 200, height: 300), layoutAspectRatio: 1.5)
        scrollView.layoutIfNeeded()

        XCTAssertEqual(scrollView.readerImageView.frame.width, 402, accuracy: 0.01)
    }

    func testPagedReaderKeepsLongStripsAtFullWidth() {
        let scrollView = ZoomingImageScrollView(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        scrollView.fitsWholePage = true
        scrollView.setImage(makeImage(width: 100, height: 500), layoutAspectRatio: 5)
        scrollView.layoutIfNeeded()

        XCTAssertEqual(scrollView.contentSize, CGSize(width: 400, height: 2_000))
        XCTAssertTrue(scrollView.panGestureRecognizer.isEnabled)
    }

    // MARK: - Keeping the page on screen

    func testPageStaysOnScreenWhileItIsDecodedForANewSize() async throws {
        let url = try XCTUnwrap(URL(string: "https://images.bika.test/resize.png"))
        let loader = GatedImageDataLoader(data: try XCTUnwrap(makeImage(width: 200, height: 300).pngData()))
        let cache = ImageCache(countLimit: 10, totalCostLimit: 16 * 1_024 * 1_024)
        let scrollView = ZoomingImageScrollView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        func page(_ target: ImageDecodeTarget, url: URL) -> ZoomableImageView {
            ZoomableImageView(url: url, imageLoader: loader, imageCache: cache, decodeTarget: target)
        }

        let coordinator = page(.fitWidth(80), url: url).makeCoordinator()
        await loader.open()
        coordinator.loadImageIfNeeded(in: scrollView)
        try await waitUntil { scrollView.readerImageView.image != nil }
        let first = try XCTUnwrap(scrollView.readerImageView.image)

        // Unfolded: the old decode stays until the new one is ready.
        await loader.close()
        coordinator.parent = page(.fitWidth(160), url: url)
        coordinator.loadImageIfNeeded(in: scrollView)
        XCTAssertTrue(scrollView.readerImageView.image === first)

        await loader.open()
        try await waitUntil { scrollView.readerImageView.image !== first }
        XCTAssertNotNil(scrollView.readerImageView.image)

        // A different page must not show the previous one while it loads.
        await loader.close()
        coordinator.parent = page(.fitWidth(160), url: try XCTUnwrap(URL(string: "https://images.bika.test/next.png")))
        coordinator.loadImageIfNeeded(in: scrollView)
        XCTAssertNil(scrollView.readerImageView.image)
        coordinator.cancelLoading()
        await loader.open()
    }

    // MARK: - Helpers

    private func makeImage(width: CGFloat, height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.gray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("timed out")
    }
}

/// Holds requests back while closed, so a test can look at what is shown during a load.
private actor GatedImageDataLoader: ImageDataLoading {
    private let imageData: Data
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(data: Data) {
        imageData = data
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }

    func close() {
        isOpen = false
    }

    func data(from url: URL) async throws -> Data {
        if !isOpen {
            await withCheckedContinuation { waiters.append($0) }
        }
        return imageData
    }
}
