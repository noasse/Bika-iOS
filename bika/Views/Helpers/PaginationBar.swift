import SwiftUI

/// Down the trailing side of a list: where in it the reader is, and the pages either side.
struct ComicPageControls: View {
    let pager: ComicPager
    /// To the page before or after.
    let onTurn: (Int) -> Void
    /// To any page.
    let onJump: (Int) -> Void
    let onGoBack: () -> Void

    @State private var showsPicker = false

    var body: some View {
        VStack(spacing: 10) {
            if let returnPage = pager.returnPage, returnPage != pager.currentPage {
                Button(action: onGoBack) {
                    VStack(spacing: 1) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.caption.weight(.semibold))
                        Text("\(returnPage)")
                            .font(.caption2.monospacedDigit())
                    }
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
                }
                .floatingGlass(in: Circle())
                .disabled(pager.isLoading)
                .accessibilityLabel("回到第 \(returnPage) 页")
                .accessibilityIdentifier("pagination.return")
                .transition(.scale.combined(with: .opacity))
            }

            VStack(spacing: 0) {
                turnButton(
                    "上一页",
                    icon: "chevron.up",
                    isEnabled: pager.currentPage > 1,
                    isLoading: pager.isLoadingPrevious
                ) { onTurn(pager.currentPage - 1) }
                    .accessibilityIdentifier("pagination.previous")

                Button {
                    showsPicker = true
                } label: {
                    VStack(spacing: 3) {
                        Text("\(pager.currentPage)")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                        Capsule()
                            .fill(.primary.opacity(0.3))
                            .frame(width: 16, height: 1)
                        Text("\(pager.totalPages)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 4)
                    .frame(width: 48, height: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("第 \(pager.currentPage) 页，共 \(pager.totalPages) 页")
                .accessibilityHint("选择页码")
                .accessibilityIdentifier("pagination.pageIndicator")
                .popover(isPresented: $showsPicker, arrowEdge: .trailing) {
                    ComicPagePicker(currentPage: pager.currentPage, totalPages: pager.totalPages) { page in
                        showsPicker = false
                        onJump(page)
                    }
                    .presentationCompactAdaptation(.popover)
                }

                // The next page is usually on its way already, being near the end of this one.
                turnButton(
                    "下一页",
                    icon: "chevron.down",
                    isEnabled: pager.currentPage < pager.totalPages,
                    isLoading: pager.isLoadingNext && !pager.contains(pager.currentPage + 1)
                ) { onTurn(pager.currentPage + 1) }
                    .accessibilityIdentifier("pagination.next")
            }
            .floatingGlass(in: Capsule())
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.25), value: pager.returnPage)
    }

    private func turnButton(
        _ title: String,
        icon: String,
        isEnabled: Bool,
        isLoading: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Group {
                if isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: icon)
                        .font(.body.weight(.semibold))
                }
            }
            .frame(width: 48, height: 48)
            .contentShape(Rectangle())
        }
        .disabled(!isEnabled || isLoading || pager.isLoading)
        .opacity(isEnabled ? 1 : 0.3)
        .accessibilityLabel(title)
    }
}

/// Any page of a list: roughly with the slider, exactly with the buttons or by typing.
private struct ComicPagePicker: View {
    let currentPage: Int
    let totalPages: Int
    let onPick: (Int) -> Void

    @State private var page: Int
    @State private var text: String
    @FocusState private var isTyping: Bool

    init(currentPage: Int, totalPages: Int, onPick: @escaping (Int) -> Void) {
        self.currentPage = currentPage
        self.totalPages = totalPages
        self.onPick = onPick
        _page = State(initialValue: currentPage)
        _text = State(initialValue: "\(currentPage)")
    }

    /// `nil` while what is typed is not a page of the list.
    private var chosenPage: Int? {
        guard isTyping else { return page }
        return Int(text).flatMap { (1...totalPages).contains($0) ? $0 : nil }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField("页码", text: $text)
                    .font(.title.weight(.semibold).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.numberPad)
                    .focused($isTyping)
                    .frame(width: 100)
                    .accessibilityIdentifier("pagination.pageField")
                Text("/ \(totalPages) 页")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 100, alignment: .leading)
            }

            HStack(spacing: 4) {
                stepButton("minus", by: -1)
                Slider(
                    value: Binding(get: { Double(page) }, set: { choose(Int($0.rounded())) }),
                    in: 1...Double(max(totalPages, 2))
                )
                .tint(Color.accentPink)
                .sensoryFeedback(.selection, trigger: page)
                .accessibilityIdentifier("pagination.slider")
                stepButton("plus", by: 1)
            }

            Button {
                if let chosenPage { onPick(chosenPage) }
            } label: {
                Text(chosenPage.map { "前往第 \($0) 页" } ?? "没有这一页")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.accentPink, in: Capsule())
                    .contentShape(Capsule())
            }
            .disabled(chosenPage == nil || chosenPage == currentPage)
            .opacity(chosenPage == nil || chosenPage == currentPage ? 0.45 : 1)
            .accessibilityIdentifier("pagination.go")
        }
        .buttonStyle(.plain)
        .padding(18)
        .frame(width: 300)
        .onChange(of: text) { _, _ in
            if isTyping, let chosenPage { page = chosenPage }
        }
    }

    private func stepButton(_ icon: String, by step: Int) -> some View {
        Button {
            choose(page + step)
        } label: {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonRepeatBehavior(.enabled)
        .disabled(!(1...totalPages).contains(page + step))
        .accessibilityLabel(step < 0 ? "减一页" : "加一页")
    }

    private func choose(_ newPage: Int) {
        isTyping = false
        page = min(max(newPage, 1), totalPages)
        text = "\(page)"
    }
}

private extension View {
    @ViewBuilder
    func floatingGlass(in shape: some Shape) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
        }
    }
}
