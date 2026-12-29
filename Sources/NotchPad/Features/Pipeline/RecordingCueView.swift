import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Compact dark focus/cue strip positioned directly below the MacBook notch camera.
struct RecordingCueView: View {
    let model: AppModel
    @ObservedObject var cue: RecordingCueState
    let headerHeight: CGFloat
    let hasPhysicalNotch: Bool
    let inset: CGFloat

    @State private var noteDraft = ""
    @State private var appendNotice: String?
    @State private var appendIsError = false
    @FocusState private var noteFocused: Bool
    private let noteFieldID = UUID()

    var body: some View {
        if let item = cue.activeCue {
            let total = max(1, item.bullets.count)
            let safeIndex = min(max(cue.stepIndex, 0), total - 1)
            let prevIndex = safeIndex > 0 ? safeIndex - 1 : nil
            let nextIndex = safeIndex + 1 < total ? safeIndex + 1 : nil
            let accent = cue.shieldEnabled ? Theme.amber : Theme.cyan

            VStack(alignment: .leading, spacing: 8) {
                if hasPhysicalNotch {
                    Color.clear.frame(height: max(0, headerHeight - 4))
                }

                HStack(spacing: 8) {
                    Circle()
                        .fill(accent)
                        .frame(width: 6.5, height: 6.5)

                    Text(item.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.text.opacity(0.82))
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    Text("\(safeIndex + 1) / \(total)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(accent.opacity(0.14)))

                    Button {
                        cue.toggleShield()
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: cue.shieldEnabled ? "eye.slash.fill" : "eye.slash")
                                .font(.system(size: 9, weight: .semibold))
                            Text(cue.shieldEnabled ? L.s("隐身中", "Shield On") : L.s("免打扰", "Shield"))
                                .font(.system(size: 9.5, weight: .medium))
                        }
                        .foregroundStyle(cue.shieldEnabled ? Theme.amber : Theme.dim)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(cue.shieldEnabled ? Theme.amber.opacity(0.16) : Theme.field))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(L.s("切换演示/录制免打扰锁（禁用悬停展开并设置窗口采集隐身）", "Toggle Presentation/Recording Shield (disables hover expand & sets capture sharing type)"))

                    ToolbarIconButton(
                        systemName: "xmark",
                        color: Theme.dim,
                        size: 9.5,
                        frameSize: 20,
                        helpText: L.s("退出提词聚焦条 (Esc)", "Exit Focus Cue (Esc)")
                    ) {
                        cue.stop()
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    if let prevIndex {
                        contextRow(text: item.bullets[prevIndex], index: prevIndex)
                    }

                    HStack(alignment: .center, spacing: 10) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(accent)
                            .frame(width: 3)
                            .padding(.vertical, 2)

                        Text(item.bullets[safeIndex])
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Theme.text)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 3) {
                            ToolbarIconButton(
                                systemName: "chevron.up",
                                color: safeIndex > 0 ? Theme.dim : Theme.faint.opacity(0.4),
                                size: 10,
                                frameSize: 22,
                                helpText: L.s("上一条 (↑)", "Previous (↑)")
                            ) {
                                cue.stepPrevious()
                            }
                            .disabled(safeIndex == 0)

                            ToolbarIconButton(
                                systemName: "chevron.down",
                                color: nextIndex != nil ? Theme.dim : Theme.faint.opacity(0.4),
                                size: 10,
                                frameSize: 22,
                                helpText: L.s("下一条 (↓ / Space)", "Next (↓ / Space)")
                            ) {
                                cue.stepNext()
                            }
                            .disabled(nextIndex == nil)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(accent.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(accent.opacity(0.22), lineWidth: 0.8)
                            )
                    )

                    if let nextIndex {
                        contextRow(text: item.bullets[nextIndex], index: nextIndex)
                    }
                    if let afterNext = nextIndex.flatMap({ $0 + 1 < total ? $0 + 1 : nil }) {
                        contextRow(text: item.bullets[afterNext], index: afterNext)
                    }
                }

                Spacer(minLength: 0)

                if item.sourceFilePath != nil, cue.activeSpec != nil {
                    noteCaptureRow(item: item, accent: accent)
                }
            }
            .padding(.horizontal, inset + 12)
            .padding(.top, hasPhysicalNotch ? 2 : 10)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .onChange(of: noteFocused) { _, focused in
                model.setFieldFocused(noteFieldID, focused)
            }
            .onDisappear {
                model.setFieldFocused(noteFieldID, false)
            }
        }
    }

    private func contextRow(text: String, index: Int) -> some View {
        Button {
            cue.jump(to: index)
        } label: {
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.dim.opacity(0.75))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 2.5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func noteCaptureRow(item: RecordingCueItem, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.faint)

                TextField(L.s("追加备注或打点，回车写回原文件子项…", "Append a cue note or marker (Return saves as child bullet)…"), text: $noteDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.text.opacity(0.92))
                    .focused($noteFocused)
                    .onSubmit {
                        submitNote(item: item)
                    }

                if !noteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(L.s("写入", "Save")) {
                        submitNote(item: item)
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(accent)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.field))

            if let appendNotice {
                Text(appendNotice)
                    .font(.system(size: 9.5))
                    .foregroundStyle(appendIsError ? Theme.pink : accent)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func submitNote(item: RecordingCueItem) {
        let trimmed = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let filePath = item.sourceFilePath,
              let lineIndex = item.lineIndex,
              let expectedRaw = item.expectedRawLine,
              let spec = cue.activeSpec
        else { return }

        let target = MarkdownPipelineItem(
            id: item.id,
            filePath: filePath,
            lineIndex: lineIndex,
            stageIndex: nil,
            isDone: false,
            title: item.title,
            rawTitle: item.title,
            rawLine: expectedRaw
        )
        noteDraft = ""
        appendNotice = nil
        model.pipelineFiles.appendChildLine(target, childText: trimmed, spec: spec) { result in
            switch result {
            case .success(let items):
                cue.updateAfterAppend(items: items)
                appendIsError = false
                appendNotice = L.s("已追加到原条目子项", "Appended to source child lines")
            case .failure(let err):
                if noteDraft.isEmpty { noteDraft = trimmed }
                appendIsError = true
                appendNotice = err.localizedMessage
            }
        }
    }
}
