import SwiftUI
import UIKit

@MainActor
final class ZoomingImageScrollView: UIScrollView {
    let readerImageView = UIImageView()
    var onBoundsSizeChange: ((CGSize) -> Void)?

    private let spinner = UIActivityIndicatorView(style: .medium)
    private var needsBaseImageLayout = true
    private var lastBaseLayoutBoundsSize = CGSize.zero
    private var layoutAspectRatio: CGFloat?
    /// Shrink a page taller than the bounds until all of it shows, instead of always filling
    /// the width. For the paged reader, where a wide window would otherwise show half a page.
    var fitsWholePage = false {
        didSet {
            guard fitsWholePage != oldValue else { return }
            needsBaseImageLayout = true
            setNeedsLayout()
        }
    }

    /// Where a page narrower than the bounds sits. Two facing pages meet in the middle.
    enum HorizontalPlacement {
        case left, center, right
    }

    var horizontalPlacement = HorizontalPlacement.center {
        didSet {
            guard horizontalPlacement != oldValue else { return }
            setNeedsLayout()
        }
    }

    /// Pages taller than this are strips meant to be scrolled; fitted whole they would be
    /// slivers, so they keep filling the width.
    static let longStripAspectRatio: CGFloat = 2
    private var translationOverlay: MangaTranslationOverlayView?
    /// While the page is long-pressed, to compare with the original.
    var showsOriginalWhilePressed = false { didSet { applyTranslationVisibility() } }

    /// Shows the page's translation. `nil` removes it.
    func setTranslationState(_ state: MangaTranslationOverlayView.State?) {
        guard let state else {
            translationOverlay?.removeFromSuperview()
            translationOverlay = nil
            return
        }
        let overlay = translationOverlay ?? {
            let overlay = MangaTranslationOverlayView(frame: readerImageView.bounds)
            // A subview of the image view, so it zooms and pans with the page; below the
            // debug overlay, so recognition boxes stay visible over translations.
            readerImageView.insertSubview(overlay, at: 0)
            translationOverlay = overlay
            return overlay
        }()
        overlay.imageSize = readerImageView.image?.size ?? .zero
        overlay.zoomScale = zoomScale
        overlay.state = state
        applyTranslationVisibility()
    }

    /// After zooming: re-render translated text at the new scale.
    func updateTranslationZoom() {
        translationOverlay?.zoomScale = zoomScale
    }

    private func applyTranslationVisibility() {
        translationOverlay?.isHidden = showsOriginalWhilePressed
    }
#if DEBUG
    private var textDebugOverlay: MangaTextDebugOverlayView?

    /// Shows what the translation pipeline found on this page. `nil` removes the overlay.
    func setTextDebugState(_ state: MangaTextDebugOverlayView.State?) {
        guard let state else {
            textDebugOverlay?.removeFromSuperview()
            textDebugOverlay = nil
            return
        }
        let overlay = textDebugOverlay ?? {
            let overlay = MangaTextDebugOverlayView(frame: readerImageView.bounds)
            // A subview of the image view, so it zooms and pans with the page.
            readerImageView.addSubview(overlay)
            textDebugOverlay = overlay
            return overlay
        }()
        overlay.imageSize = readerImageView.image?.size ?? .zero
        overlay.state = state
    }
#endif

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureSubviews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureSubviews()
    }

    func setImage(_ image: UIImage?) {
        let imageSize = image?.size ?? .zero
        let aspectRatio = imageSize.width > 0 && imageSize.height > 0
            ? imageSize.height / imageSize.width
            : 1
        setImage(image, layoutAspectRatio: aspectRatio)
    }

    func setImage(
        _ image: UIImage?,
        layoutAspectRatio: CGFloat
    ) {
        if readerImageView.image == nil, image == nil {
            return
        }
        if zoomScale != minimumZoomScale {
            setZoomScale(minimumZoomScale, animated: false)
        }
        readerImageView.image = image
        self.layoutAspectRatio = Self.validatedAspectRatio(layoutAspectRatio, image: image)
        // Translations belong to the previous image.
        setTranslationState(nil)
#if DEBUG
        // Results belong to the previous image.
        setTextDebugState(nil)
#endif
        readerImageView.frame = .zero
        contentSize = .zero
        needsBaseImageLayout = true
        setNeedsLayout()
    }

    /// Swaps in another decode of the page already shown. Zoom, scroll position and the
    /// overlays belong to the page, not to the decode, so they stay.
    func replaceImage(_ image: UIImage) {
        readerImageView.image = image
        translationOverlay?.imageSize = image.size
#if DEBUG
        textDebugOverlay?.imageSize = image.size
#endif
    }

    func setLoading(_ isLoading: Bool) {
        if isLoading {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutImageForCurrentBounds()
        refreshPanInterception()
        translationOverlay?.frame = readerImageView.bounds
#if DEBUG
        // Zoom scales the image view with a transform, which leaves its bounds alone; only a
        // relayout changes them, and the overlay follows here.
        textDebugOverlay?.frame = readerImageView.bounds
#endif
        onBoundsSizeChange?(bounds.size)
    }

    /// Take pan gestures only when this page actually has somewhere to scroll.
    ///
    /// Every page sits in its own scroll view nested inside the reader's. While a page fits its
    /// row exactly — the normal state in the vertical reader — an enabled pan recognizer would
    /// swallow drags that belong to the chapter, so zooming one page used to strand the reader
    /// on it until the page was zoomed back out. Only the pan recognizer is touched: pinch and
    /// double-tap stay live, so a page can still be zoomed from rest, and panning comes back as
    /// soon as there is something to pan across.
    private func refreshPanInterception() {
        let scrollableWidth = contentSize.width - bounds.width
        let scrollableHeight = contentSize.height - bounds.height
        let hasSomewhereToScroll = scrollableWidth > 0.5 || scrollableHeight > 0.5
        panGestureRecognizer.isEnabled = hasSomewhereToScroll || zoomScale > minimumZoomScale
    }

    /// Called while zooming, when `contentSize` grows past the bounds and panning must come back.
    func refreshPanInterceptionAfterZoom() {
        refreshPanInterception()
    }

    func centerImage() {
        let boundsSize = bounds.size
        var frameToCenter = readerImageView.frame

        let spareWidth = max(boundsSize.width - frameToCenter.width, 0)
        frameToCenter.origin.x = switch horizontalPlacement {
        case .left: 0
        case .center: spareWidth / 2
        case .right: spareWidth
        }
        frameToCenter.origin.y = frameToCenter.height < boundsSize.height
            ? (boundsSize.height - frameToCenter.height) / 2
            : 0
        readerImageView.frame = frameToCenter
    }

    private func configureSubviews() {
        // Owned here rather than by the SwiftUI wrapper: pan interception is derived from the
        // zoom scale, so a scroll view that had not been configured yet would reason about
        // gestures from the wrong bounds.
        minimumZoomScale = 1
        maximumZoomScale = 4
        bouncesZoom = true
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        backgroundColor = UIColor(white: 0.1, alpha: 1)

        readerImageView.contentMode = .scaleAspectFit
        readerImageView.clipsToBounds = true
        addSubview(readerImageView)

        spinner.color = .gray
        spinner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: frameLayoutGuide.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: frameLayoutGuide.centerYAnchor),
        ])
        spinner.startAnimating()
    }

    private func layoutImageForCurrentBounds() {
        guard readerImageView.image != nil else { return }
        let boundsSize = bounds.size
        guard boundsSize.width > 0, boundsSize.height > 0 else { return }

        let boundsChanged = boundsSize != lastBaseLayoutBoundsSize
        guard needsBaseImageLayout || boundsChanged || zoomScale != minimumZoomScale else {
            centerImage()
            return
        }

        if boundsChanged, zoomScale != minimumZoomScale {
            setZoomScale(minimumZoomScale, animated: false)
        }

        guard zoomScale == minimumZoomScale else {
            centerImage()
            return
        }

        guard let layoutAspectRatio else { return }
        var fitWidth = boundsSize.width
        if fitsWholePage, layoutAspectRatio <= Self.longStripAspectRatio {
            fitWidth = min(fitWidth, boundsSize.height / layoutAspectRatio)
        }
        readerImageView.frame = CGRect(x: 0, y: 0, width: fitWidth, height: fitWidth * layoutAspectRatio)
        contentSize = readerImageView.frame.size
        lastBaseLayoutBoundsSize = boundsSize
        needsBaseImageLayout = false
        // The page is always drawn at its natural ratio. While the vertical reader's row
        // height is still an estimate the image simply sits letterboxed or clipped inside it,
        // and settles when the real ratio lands. Hiding it until the two agreed — which is what
        // this used to do — turned any height that never converged into a permanently blank page.
        centerImage()
    }

    private static func validatedAspectRatio(
        _ aspectRatio: CGFloat,
        image: UIImage?
    ) -> CGFloat? {
        if aspectRatio.isFinite, aspectRatio > 0 {
            return aspectRatio
        }

        let imageSize = image?.size ?? .zero
        guard imageSize.width.isFinite,
              imageSize.height.isFinite,
              imageSize.width > 0,
              imageSize.height > 0 else {
            return nil
        }
        return imageSize.height / imageSize.width
    }
}

struct ZoomableImageView: UIViewRepresentable {
    let url: URL?
    let imageLoader: any ImageDataLoading
    let imageCache: ImageCache
    /// Supplied by the caller rather than derived from this view's bounds, so the prefetcher
    /// and the visible page decode — and cache — against exactly the same target.
    /// `nil` means the layout has not produced a usable size yet; nothing is loaded until it does.
    var decodeTarget: ImageDecodeTarget?
    var pageID: ReaderPageID? = nil
    /// Show the whole page rather than filling the width; see `ZoomingImageScrollView`.
    var fitsWholePage = false
    var horizontalPlacement = ZoomingImageScrollView.HorizontalPlacement.center
    /// A small decode of the page, shown until the real one is ready.
    var previewImage: UIImage? = nil
    var diagnosticPurpose: ImageDiagnosticPurpose = .readerVisible
    var diagnostics: any ImageDiagnosticsRecording = ImageDiagnosticsService.shared
    var onImageAspectRatio: ((CGFloat) -> Void)?
    /// Reports where the tap was in the window: a page may cover only half of it.
    var onSingleTap: ((CGPoint) -> Void)?
    /// Debug builds: run the translation pipeline's text recognition on this page and draw
    /// what it found. Ignored in release builds.
    var debugRecognizesText = false
    /// Translate this page into the language and show the translation; nil shows the
    /// original and does no translation work.
    var translationTarget: MangaTranslationLanguage? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> ZoomingImageScrollView {
        let scrollView = ZoomingImageScrollView()
        scrollView.delegate = context.coordinator
        scrollView.fitsWholePage = fitsWholePage
        scrollView.horizontalPlacement = horizontalPlacement

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleSingleTap(_:))
        )
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        scrollView.addGestureRecognizer(singleTap)

        // Holding a finger on a translated page shows the original underneath.
        let press = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleLongPress(_:))
        )
        press.minimumPressDuration = 0.35
        scrollView.addGestureRecognizer(press)

        scrollView.onBoundsSizeChange = { [weak coordinator = context.coordinator, weak scrollView] _ in
            guard let scrollView else { return }
            coordinator?.loadImageIfNeeded(in: scrollView)
        }
        return scrollView
    }

    func updateUIView(_ scrollView: ZoomingImageScrollView, context: Context) {
        context.coordinator.parent = self
        scrollView.fitsWholePage = fitsWholePage
        scrollView.horizontalPlacement = horizontalPlacement
        context.coordinator.loadImageIfNeeded(in: scrollView)
        context.coordinator.refreshTranslation(in: scrollView)
#if DEBUG
        context.coordinator.refreshTextDebug(in: scrollView)
#endif
    }

    static func dismantleUIView(_ scrollView: ZoomingImageScrollView, coordinator: Coordinator) {
        coordinator.cancelLoading()
        scrollView.onBoundsSizeChange = nil
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate {
        /// Which page is shown, whatever size it was decoded at.
        private struct PageIdentity: Equatable {
            let url: URL
            let pageID: ReaderPageID?
        }
        private struct DisplayIdentity: Equatable {
            let cacheIdentity: String
            let page: PageIdentity
        }

        var parent: ZoomableImageView
        private var loadedIdentity: DisplayIdentity?
        private var loadingIdentity: DisplayIdentity?
        private var loadTask: Task<Void, Never>?
        private var displayedAsset: DecodedImageAsset?
        private struct TranslationIdentity: Equatable {
            let page: PageIdentity
            let target: MangaTranslationLanguage
        }
        private var translatedIdentity: TranslationIdentity?
        private var translationTask: Task<Void, Never>?
#if DEBUG
        private var recognisedIdentity: PageIdentity?
        private var recognitionTask: Task<Void, Never>?
#endif

        init(parent: ZoomableImageView) {
            self.parent = parent
        }

        deinit {
            loadTask?.cancel()
            translationTask?.cancel()
#if DEBUG
            recognitionTask?.cancel()
#endif
        }

#if DEBUG
        /// Runs text recognition on the page currently shown, once per page, when enabled.
        func refreshTextDebug(in scrollView: ZoomingImageScrollView) {
            guard parent.debugRecognizesText else {
                recognitionTask?.cancel()
                recognitionTask = nil
                recognisedIdentity = nil
                scrollView.setTextDebugState(nil)
                return
            }
            guard let identity = loadedIdentity?.page,
                  let asset = displayedAsset,
                  identity != recognisedIdentity else { return }

            recognitionTask?.cancel()
            recognisedIdentity = identity
            scrollView.setTextDebugState(.recognising)

            recognitionTask = Task { [weak self, weak scrollView] in
                let outcome: Result<([MangaTextBlock], Int), Error>
                do {
                    // Through the translator, so a page being translated is not recognised a
                    // second time for the overlay: it shares the result, and the cache.
                    // The time reported is the work itself (0 from the cache), not the wait.
                    guard let url = self?.parent.url else { return }
                    let translator = await MangaTranslationService.shared.translator()
                    let value = try await translator.recognize(pageURL: url, image: {
                        guard let cgImage = asset.image.cgImage else { throw CocoaError(.fileReadCorruptFile) }
                        return cgImage
                    })
                    outcome = .success((value.blocks, value.milliseconds))
                } catch is CancellationError {
                    // The page went away or changed; whoever replaced it owns the overlay now.
                    return
                } catch {
                    outcome = .failure(error)
                }

                guard !Task.isCancelled, let self, let scrollView, self.recognisedIdentity == identity else { return }
                switch outcome {
                case .success(let (blocks, milliseconds)):
                    scrollView.setTextDebugState(.finished(blocks: blocks, milliseconds: milliseconds))
                case .failure(let error):
                    scrollView.setTextDebugState(.failed(error.localizedDescription))
                }
            }
        }
#endif

        /// Translates the page shown, once per page and language, when a language is set.
        func refreshTranslation(in scrollView: ZoomingImageScrollView) {
            guard let target = parent.translationTarget, let url = parent.url else {
                translationTask?.cancel()
                translationTask = nil
                translatedIdentity = nil
                scrollView.setTranslationState(nil)
                return
            }
            guard let page = loadedIdentity?.page, let asset = displayedAsset else { return }
            let identity = TranslationIdentity(page: page, target: target)
            guard identity != translatedIdentity else { return }

            translationTask?.cancel()
            translatedIdentity = identity
            scrollView.setTranslationState(.translating)
            translationTask = Task { [weak self, weak scrollView] in
                let state: MangaTranslationOverlayView.State
                do {
                    let translator = await MangaTranslationService.shared.translator()
                    let result = try await translator.translate(pageURL: url, image: {
                        guard let image = asset.image.cgImage else { throw CocoaError(.fileReadCorruptFile) }
                        return image
                    }, to: target)
                    // Each cover is painted in the tone around its text.
                    let ground = asset.image.cgImage.flatMap(MangaPageGround.init(image:))
                    state = .translated(
                        blocks: result.blocks,
                        translations: result.translations,
                        grounds: result.blocks.map { ground?.level(around: $0.textBounds) ?? 1 }
                    )
                } catch is CancellationError {
                    // The page went away or changed; whoever replaced it owns the overlay.
                    return
                } catch {
                    state = .failed(error.localizedDescription)
                }
                guard !Task.isCancelled, let self, let scrollView, self.translatedIdentity == identity else { return }
                scrollView.setTranslationState(state)
            }
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            (scrollView as? ZoomingImageScrollView)?.readerImageView
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            (scrollView as? ZoomingImageScrollView)?.updateTranslationZoom()
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            guard let scrollView = scrollView as? ZoomingImageScrollView else { return }
            scrollView.centerImage()
            scrollView.refreshPanInterceptionAfterZoom()
        }

        func loadImageIfNeeded(in scrollView: ZoomingImageScrollView) {
            guard let url = parent.url else {
                cancelLoading()
                loadedIdentity = nil
                scrollView.setImage(nil)
                scrollView.setLoading(false)
                return
            }

            guard let target = parent.decodeTarget, target.isUsable else { return }
            let identity = DisplayIdentity(
                cacheIdentity: ImageCache.cacheIdentity(
                    for: url,
                    target: target,
                    overscan: 2
                ),
                page: PageIdentity(url: url, pageID: parent.pageID)
            )
            guard identity != loadingIdentity else { return }
            guard identity != loadedIdentity else {
                // Back to the size already shown (folded and unfolded again) before the other
                // size arrived: it must not replace this one.
                loadTask?.cancel()
                loadTask = nil
                loadingIdentity = nil
                return
            }

            loadTask?.cancel()
            loadingIdentity = identity
            // Only the size changed: keep showing the page, and its translation, until the new
            // decode is ready, rather than going blank on every fold, unfold or rotation.
            if loadedIdentity?.page != identity.page {
                loadedIdentity = nil
                translationTask?.cancel()
                translationTask = nil
                translatedIdentity = nil
                displayedAsset = nil
#if DEBUG
                recognitionTask?.cancel()
                recognitionTask = nil
                recognisedIdentity = nil
#endif
                scrollView.setImage(parent.previewImage)
                scrollView.setLoading(parent.previewImage == nil)
            }

            let imageLoader = parent.imageLoader
            let imageCache = parent.imageCache
            let diagnostics = parent.diagnostics
            let diagnosticContext = ImageDiagnosticContext(
                purpose: parent.diagnosticPurpose,
                url: url,
                pageStableID: parent.pageID.map {
                    $0.backendPageID ?? $0.imageURL.absoluteString
                }
            )
            loadTask = Task { [weak self, weak scrollView] in
                do {
                    let asset = try await imageCache.loadAsset(
                        for: url,
                        target: target,
                        overscan: 2,
                        priority: .userInitiated,
                        imageLoader: imageLoader,
                        diagnosticContext: diagnosticContext
                    )
                    try Task.checkCancellation()
                    guard let self,
                          let scrollView,
                          self.loadingIdentity == identity else {
                        diagnostics.record(
                            Self.displayEvent(
                                context: diagnosticContext,
                                action: .cancelled,
                                error: CancellationError()
                            )
                        )
                        return
                    }
                    self.display(asset, identity: identity, in: scrollView)
                    diagnostics.record(
                        Self.displayEvent(
                            context: diagnosticContext,
                            action: .succeeded
                        )
                    )
                } catch {
                    diagnostics.record(
                        Self.displayEvent(
                            context: diagnosticContext,
                            action: Self.isCancellation(error)
                                ? .cancelled
                                : .failed,
                            error: error
                        )
                    )
                    guard self?.loadingIdentity == identity else { return }
                    self?.loadingIdentity = nil
                    scrollView?.setLoading(false)
                }
            }
        }

        func cancelLoading() {
            loadTask?.cancel()
            loadTask = nil
            loadingIdentity = nil
            translationTask?.cancel()
            translationTask = nil
            // As below: a page kept by SwiftUI must translate again when it comes back.
            translatedIdentity = nil
#if DEBUG
            recognitionTask?.cancel()
            recognitionTask = nil
            // Otherwise a page kept by SwiftUI would count as recognised and never retry,
            // leaving "识别中…" on screen with nothing scheduled to replace it.
            recognisedIdentity = nil
#endif
        }

        private func display(
            _ asset: DecodedImageAsset,
            identity: DisplayIdentity,
            in scrollView: ZoomingImageScrollView
        ) {
            let isSamePage = loadedIdentity?.page == identity.page
            loadTask = nil
            loadingIdentity = nil
            loadedIdentity = identity
            scrollView.setLoading(false)
            if isSamePage {
                scrollView.replaceImage(asset.image)
            } else {
                scrollView.setImage(
                    asset.image,
                    layoutAspectRatio: asset.layoutAspectRatio
                )
            }
            parent.onImageAspectRatio?(asset.layoutAspectRatio)
            displayedAsset = asset
            refreshTranslation(in: scrollView)
#if DEBUG
            refreshTextDebug(in: scrollView)
#endif
        }

        private static func displayEvent(
            context: ImageDiagnosticContext,
            action: ImageDiagnosticAction,
            error: Error? = nil
        ) -> ImageDiagnosticEvent {
            ImageDiagnosticEvent(
                sequence: 0,
                timestamp: Date(),
                requestID: context.requestID,
                networkRequestID: nil,
                purpose: context.purpose,
                stage: .display,
                action: action,
                url: context.url,
                cacheIdentity: nil,
                httpStatus: nil,
                responseBytes: nil,
                durationMilliseconds: nil,
                retryAttempt: 0,
                decodeTarget: nil,
                sourcePixelSize: nil,
                decodedPixelSize: nil,
                error: error,
                metadata: ImageDiagnosticEventMetadata(
                    pageStableID: context.pageStableID,
                    contentType: nil,
                    wasCachedResponse: nil
                )
            )
        }

        private static func isCancellation(_ error: Error) -> Bool {
            error is CancellationError
                || (error as? URLError)?.code == .cancelled
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView = gesture.view as? ZoomingImageScrollView else { return }
            if scrollView.zoomScale > scrollView.minimumZoomScale {
                scrollView.setZoomScale(scrollView.minimumZoomScale, animated: true)
            } else {
                let location = gesture.location(in: scrollView.readerImageView)
                let zoomScale: CGFloat = 2
                let size = CGSize(
                    width: scrollView.bounds.width / zoomScale,
                    height: scrollView.bounds.height / zoomScale
                )
                let origin = CGPoint(
                    x: location.x - size.width / 2,
                    y: location.y - size.height / 2
                )
                scrollView.zoom(to: CGRect(origin: origin, size: size), animated: true)
            }
        }

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard let scrollView = gesture.view as? ZoomingImageScrollView else { return }
            switch gesture.state {
            case .began: scrollView.showsOriginalWhilePressed = true
            case .ended, .cancelled, .failed: scrollView.showsOriginalWhilePressed = false
            default: break
            }
        }

        @objc func handleSingleTap(_ gesture: UITapGestureRecognizer) {
            // Not `location(in: nil)`: that is turned around while the interface is upside down,
            // as on a foldable held with its hinge the other way.
            parent.onSingleTap?(gesture.location(in: gesture.view?.window))
        }
    }
}

private extension ImageDecodeTarget {
    var isUsable: Bool {
        switch self {
        case .full:
            return true
        case .fit(let size), .fill(let size):
            return size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
        case .fitWidth(let width):
            return width.isFinite && width > 0
        }
    }
}
