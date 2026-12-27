import SwiftUI
import UIKit

/// Notices when the scrolling reader is moved by its scroll indicator, held and dragged down
/// the edge, rather than by its pages.
///
/// The system reports both as the same drag. They differ in direction: the content follows a
/// finger on a page and runs against one on the indicator.
@MainActor
@Observable
final class ReaderScrollIndicatorDrag {
    /// Where the finger is down the viewport, from grabbing the indicator until scrolling ends.
    private(set) var fingerY: CGFloat?

    @ObservationIgnored weak var scrollView: UIScrollView?
    @ObservationIgnored private var startOffset: CGFloat?

    func scrollPhaseDidChange(to phase: ScrollPhase) {
        switch phase {
        case .interacting:
            startOffset = scrollView?.contentOffset.y
        case .idle:
            startOffset = nil
            if fingerY != nil { fingerY = nil }
        default:
            startOffset = nil
        }
    }

    func scrollViewDidMove() {
        guard let scrollView, let startOffset else { return }
        let pan = scrollView.panGestureRecognizer
        let location = pan.location(in: scrollView)
        let translation = pan.translation(in: scrollView)
        guard fingerY != nil || Self.isIndicatorDrag(
            startX: location.x - translation.x,
            width: scrollView.bounds.width,
            translation: translation.y,
            scrolled: scrollView.contentOffset.y - startOffset
        ) else { return }
        fingerY = location.y - scrollView.bounds.minY
    }

    nonisolated static func isIndicatorDrag(
        startX: CGFloat,
        width: CGFloat,
        translation: CGFloat,
        scrolled: CGFloat
    ) -> Bool {
        startX > width - 44 && abs(scrolled) > 4 && translation * scrolled > 0
    }
}

/// Clears the way for the page label, which goes down the same side.
struct ReaderHiddenByIndicatorDrag: ViewModifier {
    let drag: ReaderScrollIndicatorDrag

    func body(content: Content) -> some View {
        content
            .opacity(drag.fingerY == nil ? 1 : 0)
            .allowsHitTesting(drag.fingerY == nil)
            .animation(.easeOut(duration: 0.2), value: drag.fingerY == nil)
    }
}

/// The page being passed, beside the finger on the scroll indicator. A view of its own, so that
/// following the finger redraws this and not the reader.
struct ReaderScrollIndicatorLabel: View {
    let drag: ReaderScrollIndicatorDrag
    let text: String

    var body: some View {
        GeometryReader { geometry in
            if let y = drag.fingerY {
                Text(text)
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(height: 48)
                    .readerGlass()
                    .environment(\.colorScheme, .dark)
                    // Clear of the finger.
                    .padding(.trailing, 64)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .offset(y: min(max(y - 24, 60), max(geometry.size.height - 160, 60)))
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
        }
        .animation(.easeOut(duration: 0.2), value: drag.fingerY == nil)
        .allowsHitTesting(false)
    }
}
