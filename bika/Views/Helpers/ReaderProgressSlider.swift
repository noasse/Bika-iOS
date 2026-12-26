import SwiftUI

/// Where the reader is in the chapter, and a way to get anywhere else in it.
///
/// Keeps the thumb's position to itself while it is dragged, so following the finger redraws
/// this row and not the whole reader.
struct ReaderProgressSlider: View {
    let page: Int
    let pageCount: Int
    /// Runs the way the pages do.
    let isRightToLeft: Bool
    /// The counter for a page, such as "2–3/12".
    let counter: (Int) -> String
    let onBegin: () -> Void
    /// The thumb's position in pages, fractions included.
    let onMove: (Double) -> Void
    let onEnd: (Int) -> Void
    /// A step without dragging, as VoiceOver makes.
    let onStep: (Int) -> Void

    @State private var isDragging = false
    @State private var draggedValue: Double?

    private var shownPage: Int {
        draggedValue.map { min(max(Int($0.rounded()), 0), pageCount - 1) } ?? page
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(counter(shownPage))
                .font(.caption.weight(.medium).monospacedDigit())
                .fixedSize()
                .environment(\.layoutDirection, .leftToRight)

            if pageCount > 1 {
                Slider(value: value, in: 0...Double(pageCount - 1)) { isEditing in
                    isDragging = isEditing
                    if isEditing {
                        onBegin()
                    } else {
                        let page = shownPage
                        withAnimation(.snappy(duration: 0.2)) { draggedValue = nil }
                        onEnd(page)
                    }
                }
                .tint(Color.accentPink)
                // Turned around while showing, the slider moves its thumb but not its fill.
                .id(isRightToLeft)
                .sensoryFeedback(.selection, trigger: shownPage) { _, _ in isDragging }
                .accessibilityLabel("阅读进度")
                .accessibilityValue("第 \(page + 1) 页，共 \(pageCount) 页")
                .accessibilityIdentifier("reader.progress")
            } else {
                Spacer()
            }
        }
        .environment(\.layoutDirection, isRightToLeft ? .rightToLeft : .leftToRight)
    }

    private var value: Binding<Double> {
        Binding(
            get: { draggedValue ?? Double(page) },
            set: { newValue in
                if isDragging {
                    draggedValue = newValue
                    onMove(newValue)
                } else if Int(newValue.rounded()) != page {
                    onStep(Int(newValue.rounded()))
                }
            }
        )
    }
}
