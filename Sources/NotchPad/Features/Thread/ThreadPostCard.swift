import AppKit
import SwiftUI
import UniformTypeIdentifiers
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Single post card on the connected thread rail with X weighted char count ring and media attachments.
struct ThreadPostCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var composer: ThreadComposerState
    let postIndex: Int
    let totalCount: Int
    let limit: Int
    let autoSplit: Bool
    let accent: Color

    @State private var fieldID = UUID()
    @FocusState private var focused: Bool

    var body: some View {
        if composer.posts.indices.contains(postIndex) {
            let post = composer.posts[postIndex]
            let analysis = XWeightedTextCounter.analyze(post.text, maxLength: limit)
            let isLast = postIndex == totalCount - 1

            HStack(alignment: .top, spacing: 8) {
            // Connected vertical thread rail
            VStack(spacing: 0) {
                Circle()
                    .fill(focused ? accent : Theme.faint.opacity(0.65))
                    .frame(width: 7, height: 7)
                    .padding(.top, 11)
                if !isLast {
                    Rectangle()
                        .fill(Theme.hairline)
                        .frame(width: 1.5)
                        .frame(maxHeight: .infinity)
                        .padding(.top, 4)
                }
            }
            .frame(width: 10)

            VStack(alignment: .leading, spacing: 6) {
                TextEditor(text: Binding(
                    get: { composer.posts.indices.contains(postIndex) ? composer.posts[postIndex].text : "" },
                    set: { composer.updateText(at: postIndex, $0, limit: limit, autoSplit: autoSplit) }
                ))
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.text)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .frame(minHeight: totalCount == 1 ? 84 : 52, maxHeight: 170)
                .overlay(alignment: .topLeading) {
                    if post.text.isEmpty {
                        Text(postIndex == 0
                             ? L.s("写点什么…（连按三次回车或点击 + 自动拆成串推）", "What's happening? (Triple Return splits into a thread)")
                             : L.s("继续这条串推…", "Add to thread…"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.faint)
                            .padding(.top, 1)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
                .onChange(of: focused) { _, isFocused in
                    model.setFieldFocused(fieldID, isFocused)
                }
                .onDisappear {
                    model.setFieldFocused(fieldID, false)
                }

                if !post.attachmentPaths.isEmpty {
                    attachmentStrip(paths: post.attachmentPaths)
                }

                HStack(spacing: 6) {
                    cardActionIcon("photo", help: L.s("添加图片（最多 4 张）", "Attach images (up to 4)")) {
                        pickImages()
                    }
                    cardActionIcon("doc.on.clipboard", help: L.s("粘贴剪贴板图片", "Paste clipboard image")) {
                        composer.pasteImageFromClipboard(at: postIndex)
                    }
                    if totalCount > 1 {
                        cardActionIcon("arrow.up", help: L.s("上移", "Move up"), disabled: postIndex == 0) {
                            withAnimation(.easeOut(duration: 0.14)) {
                                composer.movePost(at: postIndex, by: -1)
                            }
                        }
                        cardActionIcon("arrow.down", help: L.s("下移", "Move down"), disabled: isLast) {
                            withAnimation(.easeOut(duration: 0.14)) {
                                composer.movePost(at: postIndex, by: 1)
                            }
                        }
                    }
                    cardActionIcon("plus", help: L.s("在下方插入一条", "Insert post below")) {
                        withAnimation(.easeOut(duration: 0.14)) {
                            composer.addPost(after: postIndex)
                        }
                    }
                    if totalCount > 1 || !post.text.isEmpty || !post.attachmentPaths.isEmpty {
                        cardActionIcon("xmark", help: L.s("删除这条", "Remove post")) {
                            withAnimation(.easeOut(duration: 0.14)) {
                                composer.removePost(at: postIndex)
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    if totalCount > 1 {
                        Text("\(postIndex + 1)/\(totalCount)")
                            .font(.system(size: 9.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Theme.faint)
                    }

                    XCharCountRing(weightedLength: analysis.weightedLength, limit: limit, accent: accent)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.field.opacity(focused ? 0.92 : 0.72))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(focused ? accent.opacity(0.45) : Theme.hairline, lineWidth: 0.9)
                    )
            )
            }
        }
    }

    private func cardActionIcon(
        _ symbol: String,
        help: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(disabled ? Theme.faint.opacity(0.4) : Theme.dim)
                .frame(width: 20, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
    }

    private func attachmentStrip(paths: [String]) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(paths.enumerated()), id: \.offset) { attIdx, path in
                ZStack(alignment: .topTrailing) {
                    if let img = NSImage(contentsOfFile: path) {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 48, height: 36)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.black.opacity(0.4))
                            .frame(width: 48, height: 36)
                            .overlay(
                                Image(systemName: "photo")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.faint)
                            )
                    }
                    Button {
                        composer.removeAttachment(postIndex: postIndex, attachmentIndex: attIdx)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.text)
                            .background(Circle().fill(Color.black.opacity(0.75)))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 4, y: -4)
                }
            }
        }
    }

    private func pickImages() {
        model.pickingFile = true
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image, .png, .jpeg, .gif, .webP, .tiff, .bmp]
        let response = panel.runModal()
        model.pickingFile = false
        if response == .OK {
            composer.attachImages(at: postIndex, urls: panel.urls)
        }
    }
}

/// Circular X-style character count gauge that shifts color as the post approaches or exceeds the limit.
struct XCharCountRing: View {
    let weightedLength: Int
    let limit: Int
    let accent: Color

    var body: some View {
        let remaining = limit - weightedLength
        let progress = min(max(Double(weightedLength) / Double(max(1, limit)), 0), 1)
        let ringColor: Color = remaining < 0
            ? Theme.pink
            : (remaining <= 20 ? Theme.amber : accent)
        let showNumber = remaining <= XWeightedTextCounter.countdownThreshold || limit > XWeightedTextCounter.maxStandardLength

        HStack(spacing: 4) {
            if showNumber {
                Text(limit > XWeightedTextCounter.maxStandardLength && remaining > 30
                     ? "\(weightedLength)/\(limit)"
                     : "\(remaining)")
                    .font(.system(size: 9.5, weight: remaining < 0 ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(remaining < 0 ? Theme.pink : (remaining <= 20 ? Theme.amber : Theme.dim))
            }
            ZStack {
                Circle()
                    .stroke(Theme.hairline, lineWidth: 2)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 14, height: 14)
        }
        .help("\(weightedLength) / \(limit)")
    }
}
