import SwiftUI

struct CategoriesView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var viewModel: CategoriesViewModel
    private let historyManager: ReadingHistoryManager

    /// Four across on a phone; larger tiles, as many as fit, where there is room.
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: horizontalSizeClass == .regular ? 110 : 76), spacing: 12)]
    }

    init(
        viewModel: CategoriesViewModel = CategoriesViewModel(),
        historyManager: ReadingHistoryManager? = nil
    ) {
        self.historyManager = historyManager ?? .shared
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            // Not waiting for the categories: it needs no network.
            if !historyManager.items.isEmpty {
                ContinueReadingRow(items: Array(historyManager.items.prefix(10)))
                    .padding(.top, 12)
            }

            if viewModel.isLoading && viewModel.categories.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 300)
            } else if let errorMessage = viewModel.errorMessage, viewModel.categories.isEmpty {
                VStack(spacing: 12) {
                    Text("分类加载失败")
                        .font(.headline)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(Color.secondaryText(for: colorScheme))
                        .multilineTextAlignment(.center)
                    Button("重试") {
                        Task { await viewModel.loadCategories(forceReload: true) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.accentPink)
                }
                .frame(maxWidth: .infinity, minHeight: 300)
                .padding(.horizontal, 24)
            } else if viewModel.categories.isEmpty {
                Text("暂无分类")
                    .foregroundStyle(Color.secondaryText(for: colorScheme))
                    .frame(maxWidth: .infinity, minHeight: 300)
            } else {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(viewModel.categories) { category in
                        NavigationLink(value: category) {
                            VStack(spacing: 6) {
                                GeometryReader { geometry in
                                    MediaImageView(
                                        media: category.thumb,
                                        cornerRadius: 12,
                                        targetSize: geometry.size
                                    )
                                }
                                .aspectRatio(1, contentMode: .fit)
                                Text(category.title)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }
                .padding()
            }
        }
        .background(Color.mainBg(for: colorScheme))
        .navigationTitle("分类")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await viewModel.loadCategories(forceReload: true)
        }
        .navigationDestination(for: Category.self) { category in
            ComicListView(category: category.title)
        }
        .task {
            await viewModel.loadCategories()
        }
        .task {
            await historyManager.syncFromCloud()
        }
    }
}
