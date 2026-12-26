import SwiftUI

/// What follows a chapter's last page: the way into the next one, without the toolbar.
struct ReaderChapterEndCard: View {
    let title: String
    /// `nil` after the last chapter.
    let nextTitle: String?
    /// How to go on by scrolling, such as "继续向左滑".
    let hint: String
    let onContinue: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Text("\(title) · 读完了")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.6))

            if let nextTitle {
                VStack(spacing: 6) {
                    Text("下一章")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                    Text(nextTitle)
                        .font(.title.bold())
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                Button(action: onContinue) {
                    Label("继续看", systemImage: "book.fill")
                        .font(.headline)
                        .padding(.horizontal, 28)
                        .frame(height: 50)
                        .background(Color.accentPink, in: Capsule())
                        .contentShape(Capsule())
                }
                .accessibilityIdentifier("reader.chapterEnd.continue")
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.45))
            } else {
                Text("已经是最后一章")
                    .font(.title2.bold())
                Button(action: onClose) {
                    Text("返回详情")
                        .font(.headline)
                        .padding(.horizontal, 28)
                        .frame(height: 50)
                        .background(.white.opacity(0.15), in: Capsule())
                        .contentShape(Capsule())
                }
                .accessibilityIdentifier("reader.chapterEnd.close")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .contain)
    }
}
