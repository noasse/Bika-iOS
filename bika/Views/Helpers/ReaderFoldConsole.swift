import SwiftUI

/// Fills the flat half of a device standing half open like a laptop, while the page has the
/// upright half to itself: every page of the chapter to pick from, and large buttons to turn
/// pages without lifting the phone.
struct ReaderFoldConsole<Progress: View>: View {
    let pages: [ComicPage]
    /// Pages on screen now.
    let shown: Range<Int>
    let isRightToLeft: Bool
    let hasPreviousEpisode: Bool
    let hasNextEpisode: Bool
    let imageCache: ImageCache
    let imageLoader: any ImageDataLoading
    let onSelectPage: (Int) -> Void
    /// -1 for back, 1 for on, in reading order.
    let onTurn: (Int) -> Void
    let onPreviousEpisode: () -> Void
    let onNextEpisode: () -> Void
    @ViewBuilder let progress: () -> Progress

    var body: some View {
        VStack(spacing: 14) {
            thumbnails
            progress()
                .padding(.horizontal, 24)
                .frame(height: 40)
            HStack(spacing: 12) {
                episodeButton("backward.end.fill", label: "上一章", isEnabled: hasPreviousEpisode, action: onPreviousEpisode)
                    .accessibilityIdentifier("reader.previousEpisode")
                turnButton(isLeft: true)
                turnButton(isLeft: false)
                episodeButton("forward.end.fill", label: "下一章", isEnabled: hasNextEpisode, action: onNextEpisode)
                    .accessibilityIdentifier("reader.nextEpisode")
            }
            .frame(height: 64)
            .padding(.horizontal, 20)
        }
        .padding(.top, 18)
        .padding(.bottom, 16)
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.07).ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.foldConsole")
    }

    private var thumbnails: some View {
        GeometryReader { geometry in
            // Two rows where both stay large enough to recognise a page.
            let rowCount = geometry.size.height > 230 ? 2 : 1
            let rowHeight = (geometry.size.height - CGFloat(rowCount - 1) * 8) / CGFloat(rowCount)
            let height = max(rowHeight - 20, 1)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHGrid(
                        rows: Array(repeating: GridItem(.fixed(max(rowHeight, 1)), spacing: 8), count: rowCount),
                        spacing: 10
                    ) {
                        ForEach(Array(pages.enumerated()), id: \.offset) { index, page in
                            Button { onSelectPage(index) } label: {
                                thumbnail(index, page: page, height: height)
                            }
                            .id(index)
                            .accessibilityLabel("第 \(index + 1) 页")
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.never)
                .onAppear { proxy.scrollTo(shown.lowerBound, anchor: .center) }
                .onChange(of: shown.lowerBound) { _, page in
                    withAnimation(.snappy(duration: 0.3)) { proxy.scrollTo(page, anchor: .center) }
                }
            }
        }
        .environment(\.layoutDirection, isRightToLeft ? .rightToLeft : .leftToRight)
    }

    private func thumbnail(_ index: Int, page: ComicPage, height: CGFloat) -> some View {
        let isShown = shown.contains(index)
        return VStack(spacing: 4) {
            ReaderPagePreview(
                url: page.media.imageURL,
                number: index + 1,
                imageCache: imageCache,
                imageLoader: imageLoader,
                decodeTarget: nil
            )
            .frame(width: height * 0.7, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.accentPink, lineWidth: isShown ? 3 : 0)
            }
            .opacity(isShown ? 1 : 0.6)

            Text("\(index + 1)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(isShown ? Color.accentPink : .white.opacity(0.6))
        }
        .contentShape(Rectangle())
    }

    /// The left button always turns to what is on the left.
    private func turnButton(isLeft: Bool) -> some View {
        let isOn = isLeft == isRightToLeft
        return Button { onTurn(isOn ? 1 : -1) } label: {
            HStack(spacing: 8) {
                if isLeft { Image(systemName: "chevron.left") }
                Text(isOn ? "下一页" : "上一页")
                if !isLeft { Image(systemName: "chevron.right") }
            }
            .font(.headline)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isOn ? Color.accentPink : .white.opacity(0.14), in: Capsule())
            .contentShape(Capsule())
        }
        .accessibilityIdentifier(isOn ? "reader.console.next" : "reader.console.previous")
    }

    private func episodeButton(
        _ systemImage: String,
        label: String,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3)
                .frame(width: 64)
                .frame(maxHeight: .infinity)
                .background(.white.opacity(0.08), in: Capsule())
                .contentShape(Capsule())
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }
}
