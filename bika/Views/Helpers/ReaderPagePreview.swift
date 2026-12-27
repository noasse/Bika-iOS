import SwiftUI

/// Small decodes of reader pages, shared by everything that shows a page without reading it.
nonisolated enum ReaderThumbnail {
    static let size = CGSize(width: 120, height: 180)
    private static let target = ImageDecodeTarget.fit(size)

    static func cached(for url: URL, in cache: ImageCache) -> UIImage? {
        cache.asset(for: url, target: target.bucketed)?.image
    }

    static func load(_ url: URL, cache: ImageCache, loader: any ImageDataLoading) async -> UIImage? {
        try? await cache.loadAsset(
            for: url,
            target: target,
            priority: .utility,
            imageLoader: loader,
            diagnosticContext: ImageDiagnosticContext(purpose: .readerPrefetch, url: url)
        ).image
    }
}

/// Stands in for a page while the slider passes over it: whatever decode is at hand, or the
/// page's number. A page view decodes and lays out far too much to be made dozens of times a
/// second.
struct ReaderPagePreview: View {
    let url: URL?
    let number: Int
    let imageCache: ImageCache
    let imageLoader: any ImageDataLoading
    /// The size the reader decodes pages at, to use a page it already has.
    let decodeTarget: ImageDecodeTarget?
    var alignment: Alignment = .center

    @State private var loadedImage: UIImage?

    private var image: UIImage? {
        guard let url else { return nil }
        return loadedImage
            ?? decodeTarget.flatMap { imageCache.asset(for: url, target: $0.bucketed, overscan: 2)?.image }
            ?? ReaderThumbnail.cached(for: url, in: imageCache)
    }

    var body: some View {
        ZStack(alignment: alignment) {
            Color(white: 0.1)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Text("\(number)")
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.25))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: url) {
            guard let url, image == nil else { return }
            // Pages flying past are not worth a download; the one the finger rests on is.
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            loadedImage = await ReaderThumbnail.load(url, cache: imageCache, loader: imageLoader)
        }
    }
}
