import CoreGraphics
import Foundation

/// How the paged reader groups a chapter's pages into screens of one or two pages.
nonisolated struct ReaderSpreadLayout: Equatable, Sendable {
    /// Page indices shown together, in reading order. Every page is in exactly one spread.
    let spreads: [Range<Int>]
    let isDouble: Bool

    /// - Parameter standsAlone: pages that never share a screen, such as a scan that already
    ///   holds two pages. Pairing starts over after one, so the pages after it still face the
    ///   page they face in the book.
    init(
        pageCount: Int,
        isDouble: Bool,
        firstPageAlone: Bool = true,
        standsAlone: (Int) -> Bool = { _ in false }
    ) {
        var spreads: [Range<Int>] = []
        var page = 0
        while page < pageCount {
            let isPair = isDouble
                && page + 1 < pageCount
                && !(page == 0 && firstPageAlone)
                && !standsAlone(page)
                && !standsAlone(page + 1)
            let end = page + (isPair ? 2 : 1)
            spreads.append(page..<end)
            page = end
        }
        self.spreads = spreads
        self.isDouble = isDouble
    }

    func spreadIndex(containing page: Int) -> Int? {
        var low = 0
        var high = spreads.count
        while low < high {
            let middle = (low + high) / 2
            if spreads[middle].contains(page) { return middle }
            if spreads[middle].upperBound <= page { low = middle + 1 } else { high = middle }
        }
        return nil
    }

    /// The pages on screen together with `page`; just that page when it is out of range.
    func spread(containing page: Int) -> Range<Int> {
        spreadIndex(containing: page).map { spreads[$0] } ?? page..<(page + 1)
    }

    /// The scroll position, in screens, for the slider at `page`, fractions included.
    ///
    /// Each screen stays put while the finger is around its own pages and moves over between
    /// them, so the slider passes from page to page rather than stopping half way.
    func scrubPosition(atPage page: CGFloat) -> CGFloat {
        guard let last = spreads.last else { return 0 }
        let page = min(max(page, 0), CGFloat(last.upperBound - 1))
        func middle(of index: Int) -> CGFloat {
            CGFloat(spreads[index].lowerBound + spreads[index].upperBound - 1) / 2
        }

        var index = spreadIndex(containing: Int(page)) ?? 0
        if page < middle(of: index), index > 0 { index -= 1 }
        guard page > middle(of: index), index + 1 < spreads.count else { return CGFloat(index) }

        let fraction = (page - middle(of: index)) / (middle(of: index + 1) - middle(of: index))
        let moving = min(max((fraction - 0.2) / 0.6, 0), 1)
        return CGFloat(index) + moving * moving * (3 - 2 * moving)
    }

    /// Two pages side by side need a window that is wide in itself, not merely wider than it is
    /// tall: an unfolded iPhone Duo or an iPad on its side, but not a phone.
    static func canShowTwoPages(in size: CGSize) -> Bool {
        size.width >= 700 && size.width > size.height * 1.1
    }

    /// Whether a page of this height-to-width ratio should have the screen to itself: scans of
    /// two facing pages, and long strips that are scrolled.
    static func standsAlone(aspectRatio: CGFloat?) -> Bool {
        guard let aspectRatio else { return false }
        return isWide(aspectRatio: aspectRatio) || aspectRatio > ZoomingImageScrollView.longStripAspectRatio
    }

    static func isWide(aspectRatio: CGFloat?) -> Bool {
        aspectRatio.map { $0 < 1 } ?? false
    }
}

/// The user's choices for the paged reader, changed from the reader's toolbar.
nonisolated struct ReaderPagingSettings: Equatable, Sendable {
    /// Show two pages at once where the window is wide enough.
    var showsTwoPages = true
    /// Keep the first page by itself, as a cover, so later pages pair up as they do in print.
    var firstPageAlone = true
    var readsRightToLeft = false

    private enum Keys {
        static let twoPages = "reader.twoPages"
        static let firstPageAlone = "reader.firstPageAlone"
        static let rightToLeft = "reader.rightToLeft"
    }

    static func load(from store: any KeyValueStore) -> ReaderPagingSettings {
        let defaults = ReaderPagingSettings()
        func flag(_ key: String, default defaultValue: Bool) -> Bool {
            store.string(forKey: key).map { $0 == "1" } ?? defaultValue
        }
        return ReaderPagingSettings(
            showsTwoPages: flag(Keys.twoPages, default: defaults.showsTwoPages),
            firstPageAlone: flag(Keys.firstPageAlone, default: defaults.firstPageAlone),
            readsRightToLeft: flag(Keys.rightToLeft, default: defaults.readsRightToLeft)
        )
    }

    func save(to store: any KeyValueStore) {
        store.set(showsTwoPages ? "1" : "0", forKey: Keys.twoPages)
        store.set(firstPageAlone ? "1" : "0", forKey: Keys.firstPageAlone)
        store.set(readsRightToLeft ? "1" : "0", forKey: Keys.rightToLeft)
    }
}
