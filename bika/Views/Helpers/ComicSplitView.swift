import SwiftUI

/// A list of comics, and the one picked from it: beside the list on a wide screen, such as an
/// iPhone Duo opened out on its side, and pushed over it anywhere else.
struct ComicSplitView<List: View>: View {
    @ViewBuilder let list: (ComicSplitContext) -> List

    @State private var openComic: OpenComic?
    @State private var isSplit = false
    @State private var size = CGSize.zero
    @State private var fold: ReaderFold?
    @State private var isOnTop = false
    @State private var isReading = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private struct OpenComic: Hashable {
        let id: String
    }

    var body: some View {
        HStack(spacing: 0) {
            list(ComicSplitContext(isSplit: isSplit, selectedComicID: isSplit ? openComic?.id : nil) {
                openComic = OpenComic(id: $0)
            })
            .frame(width: isSplit ? listWidth : nil)

            if isSplit {
                Divider().ignoresSafeArea()
                detail
                    .padding(.leading, verticalFold?.frame.width ?? 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onWholeSizeChange { size = $0 }
        .onGeometryChange(for: ReaderFold?.self) { ReaderFold(in: $0) } action: { fold = $0 }
        .onPreferenceChange(ReaderIsOpenKey.self) { isReading = $0 }
        .onAppear { isOnTop = true }
        .onDisappear { isOnTop = false }
        .onChange(of: wantsSplit, initial: true) { _, wantsSplit in
            if let wantsSplit { isSplit = wantsSplit }
        }
        .navigationDestination(item: pushedComic) { comic in
            PushedComic(id: comic.id) { isSplit = true }
        }
    }

    /// `nil` while it has to stay as it is: changing would close the comic being read, or move
    /// what is under the pages on top.
    private var wantsSplit: Bool? {
        guard isOnTop, !isReading, size.width > 0 else { return nil }
        return size.hasRoomForComicSplit(verticalSizeClass)
    }

    private var pushedComic: Binding<OpenComic?> {
        Binding(
            get: { isSplit ? nil : openComic },
            set: { if !isSplit { openComic = $0 } }
        )
    }

    private var verticalFold: ReaderFold? {
        fold.flatMap { $0.isVertical ? $0 : nil }
    }

    /// Held like a book, each side of the crease has one of the two.
    private var listWidth: CGFloat {
        if let verticalFold { return max(verticalFold.frame.minX, 0) }
        return min(max(size.width * 0.43, 396), 520)
    }

    @ViewBuilder
    private var detail: some View {
        if let openComic {
            ComicDetailView(comicId: openComic.id, isBesideList: true)
                .id(openComic.id)
        } else {
            VStack(spacing: 12) {
                Image(systemName: "book.pages")
                    .font(.largeTitle)
                Text("点左边的漫画，在这里看详情")
                    .font(.subheadline)
            }
            .foregroundStyle(Color.secondaryText(for: colorScheme))
        }
    }
}

struct ComicSplitContext {
    let isSplit: Bool
    /// The comic shown beside the list.
    let selectedComicID: String?
    let open: (String) -> Void
}

/// Whether a detail page has the reader open over it.
struct ReaderIsOpenKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// The comic over the list, which goes beside it instead once there is room, as on turning an
/// iPhone Duo on its side. A list is not updated while it is covered, so this has to do it.
private struct PushedComic: View {
    let id: String
    let onMoveBesideList: () -> Void

    @State private var size = CGSize.zero
    @State private var isOnTop = false
    @State private var isReading = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        ComicDetailView(comicId: id)
            .onWholeSizeChange { size = $0 }
            .onPreferenceChange(ReaderIsOpenKey.self) { isReading = $0 }
            .onAppear { isOnTop = true }
            .onDisappear { isOnTop = false }
            .onChange(of: isOnTop && !isReading && size.hasRoomForComicSplit(verticalSizeClass)) { _, belongsBesideList in
                guard belongsBesideList else { return }
                onMoveBesideList()
                dismiss()
            }
    }
}

private extension CGSize {
    /// Wide, and not merely a phone on its side. That goes by the size class, not the height, as
    /// a search field may have taken some of it.
    func hasRoomForComicSplit(_ verticalSizeClass: UserInterfaceSizeClass?) -> Bool {
        width >= 900 && width > height && verticalSizeClass == .regular
    }
}

private extension View {
    /// The size with the safe area. In whole points: the sum comes out a hair different from one
    /// layout to the next, and the list is laid out from it, which would go round and round.
    func onWholeSizeChange(_ action: @escaping (CGSize) -> Void) -> some View {
        onGeometryChange(for: CGSize.self) { geometry in
            let insets = geometry.safeAreaInsets
            return CGSize(
                width: (geometry.size.width + insets.leading + insets.trailing).rounded(),
                height: (geometry.size.height + insets.top + insets.bottom).rounded()
            )
        } action: { action($0) }
    }
}
