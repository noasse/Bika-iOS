import SwiftUI

/// The crease of a partly folded device, in the reader's coordinates.
nonisolated struct ReaderFold: Equatable, Sendable {
    let frame: CGRect

    /// The crease runs top to bottom: the device is held like an open book.
    var isVertical: Bool { frame.height > frame.width }

    init(frame: CGRect) {
        self.frame = frame
    }

    /// `nil` when nothing divides the view: the device is flat, closed, or does not fold.
    init?(in geometry: GeometryProxy) {
        // The compiler that ships with the first SDK known to have this API; older Xcodes still
        // build the reader, without fold avoidance.
#if compiler(>=6.4.4)
        guard #available(iOS 27.1, *),
              let region = geometry.reservedRegions(kind: .division).first(where: \.isActive) else { return nil }
        // Whole points, so that measuring again after laying out from it changes nothing.
        self.init(frame: region.frame.integral)
#else
        return nil
#endif
    }

    /// Room a page leaves on each side so that none of it lies in the crease.
    struct Insets: Equatable {
        var leading: CGFloat = 0
        var trailing: CGFloat = 0
        var bottom: CGFloat = 0
    }

    /// - Parameters:
    ///   - spread: the pages on screen together, `page` among them.
    ///   - isWide: the page is a scan of two facing pages. Its middle belongs on a vertical
    ///     crease, so it stays where it is.
    static func insets(
        for page: Int,
        in spread: Range<Int>,
        isDouble: Bool,
        isWide: Bool,
        fold: ReaderFold?,
        viewportSize: CGSize
    ) -> Insets {
        guard let fold, viewportSize.width > 0, viewportSize.height > 0 else { return Insets() }
        guard fold.isVertical else {
            // Standing like a laptop: the page takes the upright half.
            return Insets(bottom: max(viewportSize.height - fold.frame.minY, 0))
        }

        let middle = viewportSize.width / 2
        let crease = max(middle - fold.frame.minX, fold.frame.maxX - middle, 0)
        if spread.count == 2 {
            return page == spread.lowerBound ? Insets(trailing: crease) : Insets(leading: crease)
        }
        if isWide { return Insets() }
        // A cover sits where the second page of a pair does; any other single page, first.
        return isDouble && page == 0
            ? Insets(leading: middle + crease)
            : Insets(trailing: middle + crease)
    }
}
