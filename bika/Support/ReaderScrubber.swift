import SwiftUI
import UIKit

/// Moves the reader's pages along with the progress slider, frame by frame.
///
/// The slider reports where the finger is; pages glide there instead of jumping, and catch up
/// within a few frames. Positions are in the reader's own units: screens for the paged reader,
/// pages for the scrolling one.
@MainActor
final class ReaderScrubber {
    /// The paged reader's scroll view, found by `ReaderScrollViewFinder`.
    weak var scrollView: UIScrollView?
    /// Puts a position on screen. Set by whichever reader is showing.
    var apply: ((CGFloat) -> Void)?

    private(set) var isActive = false
    /// The scroll view is being dragged, or still moving from it.
    var isScrolling = false
    private var position: CGFloat = 0
    private var target: CGFloat = 0
    private var completion: (() -> Void)?
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?

    func begin(at position: CGFloat) {
        cancel()
        self.position = position
        target = position
        isActive = true
    }

    func move(to target: CGFloat) {
        guard isActive else { return }
        self.target = target
        startDisplayLink()
    }

    /// Glides the rest of the way and calls `completion` once there.
    func finish(at target: CGFloat, completion: @escaping () -> Void) {
        guard isActive else { return completion() }
        self.target = target
        self.completion = completion
        startDisplayLink()
    }

    func cancel() {
        displayLink?.invalidate()
        displayLink = nil
        lastTimestamp = nil
        completion = nil
        isActive = false
    }

    /// The position after `elapsed` seconds of closing in on `target`.
    ///
    /// Never more than `maximumLag` behind: across a long chapter the finger covers dozens of
    /// pages at once, and what it is over now matters more than everything in between.
    nonisolated static func position(
        from position: CGFloat,
        to target: CGFloat,
        elapsed: CFTimeInterval
    ) -> CGFloat {
        let maximumLag: CGFloat = 2
        let timeConstant = 0.055
        let start = min(max(position, target - maximumLag), target + maximumLag)
        let next = target + (start - target) * CGFloat(exp(-elapsed / timeConstant))
        return abs(next - target) < 0.001 ? target : next
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        // The link retains its target; a proxy keeps it from keeping the scrubber alive.
        let link = CADisplayLink(target: DisplayLinkProxy(self), selector: #selector(DisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    fileprivate func step(_ link: CADisplayLink) {
        let elapsed = lastTimestamp.map { link.timestamp - $0 } ?? link.duration
        lastTimestamp = link.timestamp
        position = Self.position(from: position, to: target, elapsed: elapsed)
        apply?(position)

        guard position == target else { return }
        displayLink?.invalidate()
        displayLink = nil
        lastTimestamp = nil
        if let completion {
            self.completion = nil
            isActive = false
            completion()
        }
    }

    private final class DisplayLinkProxy: NSObject {
        private weak var scrubber: ReaderScrubber?

        init(_ scrubber: ReaderScrubber) {
            self.scrubber = scrubber
        }

        @objc func tick(_ link: CADisplayLink) {
            guard let scrubber else { return link.invalidate() }
            scrubber.step(link)
        }
    }
}

/// Finds the `UIScrollView` behind a SwiftUI scroll view, whose offset can be set every frame
/// without going through a view update. Goes in the background of the scroll view's content.
struct ReaderScrollViewFinder: UIViewRepresentable {
    let onFind: (UIScrollView) -> Void

    func makeUIView(context: Context) -> FinderView {
        let view = FinderView()
        view.isUserInteractionEnabled = false
        view.onFind = onFind
        return view
    }

    func updateUIView(_ view: FinderView, context: Context) {
        view.onFind = onFind
    }

    final class FinderView: UIView {
        var onFind: ((UIScrollView) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor {
                if let scrollView = view as? UIScrollView {
                    onFind?(scrollView)
                    return
                }
                ancestor = view.superview
            }
        }
    }
}
