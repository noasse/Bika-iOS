import SwiftUI

extension View {
    /// The floating backdrop of the reader's controls: only as large as the controls, so the
    /// page stays visible around them.
    @ViewBuilder
    func readerGlass(in shape: some Shape = Capsule()) -> some View {
        if #available(iOS 26.0, *) {
            // Tinted: white controls have to stay readable over a white page.
            glassEffect(.regular.tint(.black.opacity(0.45)), in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }
}

/// Where the reader's top row goes when the status bar only takes a corner of the top edge, as
/// on an unfolded iPhone Duo held upright: beside it instead of on a row of its own.
nonisolated struct ReaderTopRowPlacement: Equatable, Sendable {
    static let rowHeight: CGFloat = 44

    /// Distance from the top of the screen.
    let top: CGFloat
    /// Room kept free for the status bar.
    let trailing: CGFloat

    /// - Parameter occlusions: areas the system covers, in the coordinates of a view filling
    ///   the window.
    init?(occlusions: [CGRect], viewportSize: CGSize) {
        guard let statusBar = occlusions.first(where: { frame in
            frame.minY <= 0
                && frame.width > frame.height
                && frame.minX > viewportSize.width * 0.6
                && frame.maxX >= viewportSize.width - 1
        }) else { return nil }
        // The time sits a little below the middle of the area reserved for it.
        top = max(statusBar.midY + 6 - Self.rowHeight / 2, 0)
        trailing = viewportSize.width - statusBar.minX
    }

    init?(in geometry: GeometryProxy) {
#if compiler(>=6.4.4)
        guard #available(iOS 27.1, *) else { return nil }
        self.init(
            occlusions: geometry.reservedRegions(kind: .occlusion).filter(\.isActive).map(\.frame),
            viewportSize: geometry.size
        )
#else
        return nil
#endif
    }
}
