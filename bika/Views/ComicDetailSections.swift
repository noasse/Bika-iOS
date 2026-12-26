import SwiftUI

struct ComicDetailHeaderSection: View {
    let detail: ComicDetail
    let colorScheme: ColorScheme
    /// A larger cover above the title rather than beside it, for a column of its own.
    var isStacked = false
    let onPreviewImage: () -> Void

    private var coverSize: CGSize {
        isStacked ? CGSize(width: 170, height: 240) : CGSize(width: 120, height: 170)
    }

    var body: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        layout {
            MediaImageView(
                media: detail.thumb,
                cornerRadius: 8,
                targetSize: coverSize
            )
            .onTapGesture(perform: onPreviewImage)

            VStack(alignment: .leading, spacing: 6) {
                Text(detail.title)
                    .font(.title3.bold())

                if let author = detail.author {
                    NavigationLink {
                        AuthorSearchResultsView(author: author)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "person")
                                .font(.caption2)
                            Text(author)
                                .font(.subheadline)
                        }
                        .foregroundStyle(Color.accentPink)
                    }
                }

                if let chineseTeam = detail.chineseTeam, !chineseTeam.isEmpty {
                    Text("汉化: \(chineseTeam)")
                        .font(.caption)
                        .foregroundStyle(Color.secondaryText(for: colorScheme))
                }

                if !isStacked { Spacer() }

                HStack(spacing: 16) {
                    ComicDetailStatLabel(
                        systemImage: "eye",
                        value: detail.totalViews ?? detail.viewsCount ?? 0,
                        colorScheme: colorScheme
                    )
                    ComicDetailStatLabel(
                        systemImage: "heart",
                        value: detail.totalLikes ?? detail.likesCount ?? 0,
                        colorScheme: colorScheme
                    )
                    if let eps = detail.epsCount {
                        ComicDetailStatLabel(
                            systemImage: "book",
                            value: eps,
                            colorScheme: colorScheme
                        )
                    }
                }
            }
        }
        .padding(.horizontal)
    }
}

struct ComicDetailActionsSection: View {
    let detail: ComicDetail
    let isDisabled: Bool
    let onToggleLike: () -> Void
    let onToggleFavourite: () -> Void

    var body: some View {
        HStack(spacing: 20) {
            ComicDetailActionButton(
                title: detail.isLiked == true ? "已喜欢" : "喜欢",
                systemImage: detail.isLiked == true ? "heart.fill" : "heart",
                tint: detail.isLiked == true ? .red : .gray,
                action: onToggleLike
            )
            .disabled(isDisabled)

            ComicDetailActionButton(
                title: detail.isFavourite == true ? "已收藏" : "收藏",
                systemImage: detail.isFavourite == true ? "star.fill" : "star",
                tint: detail.isFavourite == true ? .yellow : .gray,
                action: onToggleFavourite
            )
            .disabled(isDisabled)
        }
        .padding(.horizontal)
    }
}

struct ComicCategoriesSection: View {
    let categories: [String]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { category in
                    NavigationLink {
                        ComicListView(category: category)
                    } label: {
                        Text(category)
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.accentPink.opacity(0.15))
                            .foregroundStyle(Color.accentPink)
                            .clipShape(Capsule())
                    }
                }
            }
            .padding(.horizontal)
        }
    }
}

struct ComicTagsSection: View {
    let tags: [String]
    let colorScheme: ColorScheme

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tags, id: \.self) { tag in
                    NavigationLink {
                        TagSearchResultsView(keyword: tag)
                    } label: {
                        Text(tag)
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.gray.opacity(0.15))
                            .foregroundStyle(Color.secondaryText(for: colorScheme))
                            .clipShape(Capsule())
                    }
                }
            }
            .padding(.horizontal)
        }
    }
}

struct ComicDescriptionSection: View {
    let description: String
    let colorScheme: ColorScheme

    var body: some View {
        Text(description)
            .font(.callout)
            .foregroundStyle(Color.secondaryText(for: colorScheme))
            .padding(.horizontal)
    }
}

struct ComicEpisodesSection: View {
    let episodes: [Episode]
    /// Orders of the chapters read to the end.
    var readOrders: Set<Int> = []
    /// Order of the chapter being read.
    var currentOrder: Int?
    let isLoading: Bool
    let errorMessage: String?
    let colorScheme: ColorScheme
    let onSelectEpisode: (Int) -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("章节")
                    .font(.headline)
                Spacer()
                if !readOrders.isEmpty, !episodes.isEmpty {
                    Text("已读 \(episodes.filter { readOrders.contains($0.order) }.count)/\(episodes.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.secondaryText(for: colorScheme))
                }
            }
            .padding(.horizontal)

            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
            } else if let errorMessage, episodes.isEmpty {
                VStack(spacing: 8) {
                    Text("章节加载失败")
                        .font(.caption)
                        .foregroundStyle(Color.secondaryText(for: colorScheme))
                    Text(errorMessage)
                        .font(.caption2)
                        .foregroundStyle(Color.secondaryText(for: colorScheme))
                        .multilineTextAlignment(.center)
                    Button("重试", action: onRetry)
                        .font(.caption)
                        .buttonStyle(.borderedProminent)
                        .tint(Color.accentPink)
                        .accessibilityIdentifier("comicDetail.episodes.retry")
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal)
            } else if episodes.isEmpty {
                Text("暂无章节")
                    .font(.caption)
                    .foregroundStyle(Color.secondaryText(for: colorScheme))
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80))], spacing: 8) {
                    ForEach(Array(episodes.enumerated()), id: \.element.id) { index, episode in
                        let isCurrent = episode.order == currentOrder
                        let isRead = readOrders.contains(episode.order)
                        Button {
                            onSelectEpisode(index)
                        } label: {
                            HStack(spacing: 4) {
                                if isRead {
                                    Image(systemName: "checkmark")
                                        .font(.caption2.weight(.bold))
                                }
                                Text(episode.title)
                                    .font(isCurrent ? .caption.weight(.semibold) : .caption)
                                    .lineLimit(1)
                            }
                            .foregroundStyle(
                                isCurrent ? Color.accentPink
                                    : isRead ? Color.secondaryText(for: colorScheme) : .primary
                            )
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Color.cardBg(for: colorScheme))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Color.accentPink, lineWidth: isCurrent ? 1.5 : 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(episode.title)
                        .accessibilityValue(isCurrent ? "正在看" : isRead ? "已读" : "")
                        .accessibilityIdentifier("comicDetail.episode.\(episode.order)")
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}

struct ContinueReadingSection: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: "book.fill")
                Text(title)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right")
            }
            .font(.subheadline)
            .foregroundStyle(.white)
            .padding()
            .background(Color.accentPink)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .padding(.horizontal)
    }
}

struct ComicCommentEntrySection: View {
    let label: String
    let colorScheme: ColorScheme
    let comicId: String

    var body: some View {
        NavigationLink {
            CommentsView(comicId: comicId)
        } label: {
            HStack {
                Image(systemName: "bubble.left.and.bubble.right")
                Text(label)
                Spacer()
                Image(systemName: "chevron.right")
            }
            .font(.subheadline)
            .foregroundStyle(.primary)
            .padding()
            .background(Color.cardBg(for: colorScheme))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .padding(.horizontal)
        .accessibilityIdentifier("comicDetail.openComments")
    }
}

struct RecommendedComicsSection: View {
    let comics: [Comic]
    let isLoading: Bool
    let errorMessage: String?
    let colorScheme: ColorScheme
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("相关推荐")
                .font(.headline)
                .padding(.horizontal)

            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding()
                    .accessibilityIdentifier("comicDetail.recommended.loading")
            } else if !comics.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(comics) { comic in
                            NavigationLink {
                                ComicDetailView(comicId: comic.id)
                            } label: {
                                VStack(spacing: 6) {
                                    MediaImageView(
                                        media: comic.thumb,
                                        cornerRadius: 6,
                                        targetSize: CGSize(width: 100, height: 140)
                                    )
                                    .frame(width: 100, height: 140)

                                    Text(comic.title)
                                        .font(.caption)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                        .frame(width: 100)
                                }
                                .foregroundStyle(.primary)
                            }
                        }
                    }
                    .padding(.horizontal)
                }
            } else if let errorMessage {
                VStack(spacing: 8) {
                    Text("加载推荐失败")
                        .font(.caption)
                        .foregroundStyle(Color.secondaryText(for: colorScheme))
                    Text(errorMessage)
                        .font(.caption2)
                        .foregroundStyle(Color.secondaryText(for: colorScheme))
                        .multilineTextAlignment(.center)
                    Button("重试", action: onRetry)
                        .font(.caption)
                        .buttonStyle(.borderedProminent)
                        .tint(Color.accentPink)
                        .accessibilityIdentifier("comicDetail.recommended.retry")
                }
                .frame(maxWidth: .infinity)
                .padding()
            } else {
                Text("暂无相关推荐")
                    .font(.caption)
                    .foregroundStyle(Color.secondaryText(for: colorScheme))
                    .frame(maxWidth: .infinity)
                    .padding()
                    .accessibilityIdentifier("comicDetail.recommended.empty")
            }
        }
    }
}

private struct ComicDetailStatLabel: View {
    let systemImage: String
    let value: Int
    let colorScheme: ColorScheme

    var body: some View {
        Label("\(value)", systemImage: systemImage)
            .font(.caption)
            .foregroundStyle(Color.secondaryText(for: colorScheme))
    }
}

private struct ComicDetailActionButton: View {
    let title: String
    let systemImage: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.title3)
                Text(title)
                    .font(.caption)
            }
            .foregroundStyle(tint)
        }
    }
}
