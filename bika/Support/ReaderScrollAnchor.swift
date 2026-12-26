import CoreGraphics
import SwiftUI

/// Where the vertical reader is within the chapter, in terms that survive a change of width.
///
/// Every page's height follows the viewport's width, so when the window resizes — a foldable
/// opening, a rotation, Split View — a content offset kept in points lands on a different part
/// of the chapter. The page at the top of the viewport and how far into it the reader is do not
/// change, so those are recorded while scrolling and scrolled back to after a resize.
///
/// Deliberately not observable: rows report their frames on every scroll tick, and nothing on
/// screen depends on the recorded value.
@MainActor
final class ReaderScrollAnchor {
    private(set) var pageIndex = 0
    /// How much of the page is above the top of the viewport, from 0 to 1.
    private(set) var fraction: CGFloat = 0
    private(set) var isRestoring = false
    /// The width positions are currently recorded at. Rows laid out at any other width are
    /// ignored: they describe the old offset over new heights, the very position being
    /// corrected, and may report before the resize itself is noticed.
    private var viewportWidth: CGFloat?

    func start(viewportWidth: CGFloat) {
        self.viewportWidth = viewportWidth
        isRestoring = false
    }

    /// Forgets the width, so nothing is recorded until the next `start`: a reader that opens
    /// again lays its rows out from the top before it is scrolled to its page.
    func stop() {
        viewportWidth = nil
        isRestoring = false
    }

    /// - Parameter frame: the page's frame relative to the viewport.
    func record(pageIndex: Int, frame: CGRect) {
        guard !isRestoring,
              let viewportWidth,
              abs(frame.width - viewportWidth) < 0.5,
              frame.height > 0,
              frame.minY <= 0.5,
              frame.maxY > 0.5 else { return }
        self.pageIndex = pageIndex
        fraction = min(max(-frame.minY / frame.height, 0), 1)
    }

    /// Makes the top of a page the place to restore, as when the reader picks a page.
    func moveToTop(ofPage pageIndex: Int) {
        self.pageIndex = pageIndex
        fraction = 0
    }

    func beginRestoring() {
        isRestoring = true
    }

    /// Abandons a restore, as when the vertical reader goes away in the middle of one.
    func endRestoring() {
        isRestoring = false
    }

    /// The page taking up most of the viewport, which is the one to name to the reader. The one
    /// at the top, recorded here, may only have a strip left on screen.
    func mostVisiblePage(viewportHeight: CGFloat, pageCount: Int, pageHeight: (Int) -> CGFloat) -> Int {
        var best = (page: pageIndex, height: CGFloat.zero)
        var top = -fraction * pageHeight(pageIndex)
        for page in pageIndex..<max(pageCount, pageIndex + 1) where top < viewportHeight {
            let bottom = top + pageHeight(page)
            let visible = min(bottom, viewportHeight) - max(top, 0)
            // Of pages equally visible, the first.
            if visible > best.height + 0.5 { best = (page, visible) }
            top = bottom
        }
        return best.page
    }

    /// The page to turn back to from the one named to the reader.
    func page(before named: Int) -> Int {
        // A short page already at the top, with a taller one named below it: turning back to it
        // would go nowhere.
        if named - 1 == pageIndex, fraction < 0.01 { return pageIndex - 1 }
        return named - 1
    }

    /// The anchor that makes `scrollTo` put the recorded point at the top of the viewport.
    ///
    /// `scrollTo` lines up the same relative point of the page and of the viewport:
    /// `minY + a * page = a * viewport`. Solving for `minY = -fraction * page` gives this. A
    /// page exactly as tall as the viewport has the same position for every anchor, so the
    /// page's top is the best that can be done.
    nonisolated static func scrollAnchor(
        fraction: CGFloat,
        pageHeight: CGFloat,
        viewportHeight: CGFloat
    ) -> UnitPoint {
        let difference = pageHeight - viewportHeight
        guard fraction > 0, abs(difference) >= 1 else { return .top }
        return UnitPoint(x: 0.5, y: fraction * pageHeight / difference)
    }
}
