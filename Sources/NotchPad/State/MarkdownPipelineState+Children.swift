import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct PipelineChildEditTarget: Equatable {
    let editID: String
    let filePath: String
    let lineIndex: Int
    let expectedRawLine: String
    let originalTitle: String
    let pinKey: String
}

extension MarkdownPipelineState {
    func beginEditChild(
        editID: String,
        parent: MarkdownPipelineItem,
        node: OutlineBlockNode,
        spec: TabSpec?
    ) {
        endEdit(save: true, spec: spec)
        onBeginEdit()
        onMakeKey()
        let lineIndex = parent.lineIndex + 1 + node.lineOffset
        let rawLine = node.rawLine
        let key = ObsidianTask.makePinKey(filePath: parent.filePath, title: node.cleanTitle)
        childEditDraft = node.text
        editingChild = PipelineChildEditTarget(
            editID: editID,
            filePath: parent.filePath,
            lineIndex: lineIndex,
            expectedRawLine: rawLine,
            originalTitle: node.text,
            pinKey: key
        )
        onEditingChanged(true)
    }

    func endEditChild(save: Bool, spec: TabSpec?) {
        guard let target = editingChild else { return }
        editingChild = nil
        onEditingChanged(false)
        guard save, let spec else { return }
        let trimmed = childEditDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != target.originalTitle else { return }
        mutateChild(
            filePath: target.filePath,
            lineIndex: target.lineIndex,
            expectedRawLine: target.expectedRawLine,
            oldPinKey: target.pinKey,
            mutation: .updateTitle(trimmed),
            spec: spec
        )
    }

    func mutateChild(
        filePath: String,
        lineIndex: Int,
        expectedRawLine: String,
        oldPinKey: String,
        mutation: OutlineBulletMutation,
        spec: TabSpec,
        month: PipelineMonthPeriod? = nil,
        boundary: DayBoundary = .midnight,
        onNeedsChildrenConfirm: ((Int) -> Void)? = nil
    ) {
        writeNotice = nil
        let config = spec.markdownPipelineConfig(for: month, boundary: boundary)
        Task {
            switch await backend.mutateChildLine(
                filePath: filePath,
                lineIndex: lineIndex,
                expectedRawLine: expectedRawLine,
                mutation: mutation,
                config: config
            ) {
            case .success(let doc):
                if case .updateTitle(let rawNewTitle) = mutation {
                    let cleanNew = MarkdownLinePrimitives.cleanDisplayTitle(rawNewTitle)
                    let newKey = ObsidianTask.makePinKey(filePath: filePath, title: cleanNew)
                    if newKey != oldPinKey {
                        onChildKeyRenamed(oldPinKey, newKey)
                    }
                } else if case .delete = mutation {
                    onChildKeyRemoved(oldPinKey)
                }
                withAnimation(.easeOut(duration: 0.16)) {
                    applyDocument(doc, for: filePath)
                }
                lastLoad[filePath] = Date()
            case .failure(.hasChildren(let count)):
                onNeedsChildrenConfirm?(count)
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(filePath: filePath, spec: spec, month: month, boundary: boundary, force: true)
            }
        }
    }
}
