import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Timeline-style dark preview for composed X posts, including long-post folding at 280 weighted chars.
struct ThreadPreviewView: View {
    let posts: [XThreadPostDraft]
    let account: XAccountProfile?
    let accent: Color

    @State private var unfoldedPostIDs: Set<UUID> = []

    var body: some View {
        if posts.isEmpty {
            EmptyLine(text: L.s("暂无可预览内容，切回「写作」开始编排串推。", "Nothing to preview yet — switch to Write to compose."))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(posts.enumerated()), id: \.element.id) { idx, post in
                        let isLast = idx == posts.count - 1
                        HStack(alignment: .top, spacing: 10) {
                            VStack(spacing: 0) {
                                Circle()
                                    .fill(accent.opacity(0.22))
                                    .overlay(
                                        Text(avatarInitial)
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(accent)
                                    )
                                    .frame(width: 28, height: 28)
                                if !isLast {
                                    Rectangle()
                                        .fill(Theme.hairline)
                                        .frame(width: 1.5)
                                        .frame(maxHeight: .infinity)
                                        .padding(.vertical, 3)
                                }
                            }

                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 5) {
                                    Text(account?.name ?? L.s("马自立", "NotchPad Author"))
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Theme.text)
                                    Text(account?.handle.map { "@\($0)" } ?? "@draft")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.faint)
                                    Text("·")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.faint)
                                    Text(L.s("刚刚", "now"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.faint)
                                }

                                previewBody(for: post)

                                if !post.attachmentPaths.isEmpty {
                                    previewMediaGrid(paths: post.attachmentPaths)
                                }

                                HStack(spacing: 18) {
                                    metricIcon("bubble.left")
                                    metricIcon("arrow.2.squarepath")
                                    metricIcon("heart")
                                    metricIcon("chart.bar")
                                }
                                .padding(.top, 2)
                                .padding(.bottom, isLast ? 4 : 12)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.never)
        }
    }

    private var avatarInitial: String {
        let name = account?.name ?? "X"
        return String(name.prefix(1)).uppercased()
    }

    @ViewBuilder
    private func previewBody(for post: XThreadPostDraft) -> some View {
        let analysis = XWeightedTextCounter.analyze(post.text, maxLength: XWeightedTextCounter.maxPremiumLength)
        let shouldFold = analysis.weightedLength > XWeightedTextCounter.maxStandardLength && !unfoldedPostIDs.contains(post.id)

        if shouldFold {
            let truncated = XWeightedTextCounter.splitIntoPosts(post.text, maxLength: XWeightedTextCounter.maxStandardLength).first ?? post.text
            Text(highlighted(truncated + "…"))
                .font(.system(size: 12.5))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                unfoldedPostIDs.insert(post.id)
            } label: {
                Text(L.s("显示更多", "Show more"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.cyan)
            }
            .buttonStyle(.plain)
        } else {
            Text(highlighted(post.text))
                .font(.system(size: 12.5))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func highlighted(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        result.foregroundColor = Theme.text
        let patterns = [#"https?://[^\s<>"]+"#, #"(?:^|\s)(#[\p{L}\p{N}_]+)"#, #"(?:^|\s)(@[A-Za-z0-9_]+)"#]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            for match in regex.matches(in: text, range: nsRange) {
                let targetRange = match.numberOfRanges > 1 ? match.range(at: 1) : match.range
                guard let swiftRange = Range(targetRange, in: text),
                      let attrRange = Range(swiftRange, in: result)
                else { continue }
                result[attrRange].foregroundColor = Theme.cyan
            }
        }
        return result
    }

    private func previewMediaGrid(paths: [String]) -> some View {
        let columns = paths.count == 1 ? 1 : 2
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns),
            spacing: 4
        ) {
            ForEach(Array(paths.prefix(4).enumerated()), id: \.offset) { _, path in
                if let img = NSImage(contentsOfFile: path) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(height: paths.count == 1 ? 120 : 72)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
        .padding(.top, 2)
    }

    private func metricIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 10))
            .foregroundStyle(Theme.faint)
    }
}
