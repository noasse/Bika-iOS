import SwiftUI

/// The comics read last, one tap from the page they were left on.
struct ContinueReadingRow: View {
    let items: [ReadingHistoryManager.HistoryItem]
    var readingProgressManager: ReadingProgressManager = .shared
    @Environment(\.colorScheme) private var colorScheme

    private static let coverSize = CGSize(width: 62, height: 86)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("继续阅读")
                    .font(.headline)
                Spacer()
                NavigationLink {
                    ReadingHistoryView()
                } label: {
                    HStack(spacing: 2) {
                        Text("全部")
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.subheadline)
                    .foregroundStyle(Color.secondaryText(for: colorScheme))
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("全部阅读记录")
            }
            .padding(.horizontal)

            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(items) { item in
                        NavigationLink {
                            ComicDetailView(comicId: item.comicId, resumesReading: true)
                        } label: {
                            card(item)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("home.continue.\(item.comicId)")
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.never)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func card(_ item: ReadingHistoryManager.HistoryItem) -> some View {
        HStack(spacing: 12) {
            MediaImageView(
                media: Media(originalName: nil, path: item.thumbPath, fileServer: item.thumbServer),
                cornerRadius: 6,
                targetSize: Self.coverSize
            )
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                        .font(.caption2)
                    Text(position(of: item))
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
                .foregroundStyle(Color.accentPink)
            }
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .frame(width: 250, height: Self.coverSize.height + 16)
        .background(Color.cardBg(for: colorScheme))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }

    private func position(of item: ReadingHistoryManager.HistoryItem) -> String {
        // The saved place is newer than the history's when the app quit in the reader.
        let progress = readingProgressManager.get(comicId: item.comicId)
        guard let episode = progress?.episodeTitle ?? item.episodeTitle, !episode.isEmpty else { return "开始阅读" }
        return (progress?.pageIndex ?? item.pageIndex).map { "\(episode) · 第 \($0 + 1) 页" } ?? episode
    }
}
