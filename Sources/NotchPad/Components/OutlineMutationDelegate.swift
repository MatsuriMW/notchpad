import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Mutation callbacks allowing recursive child outline nodes to share the same edit/pin/priority/progress/status/delete flows as parent rows.
struct OutlineMutationDelegate {
    let editingNodeID: String?
    let editIDForNode: (OutlineBlockNode) -> String
    let editDraft: Binding<String>
    let sourceLabel: (OutlineBlockNode) -> String
    let sourceColor: Color
    let editorSource: EditorItemSource
    let contextFilePath: String?
    let keywordConfig: ObsidianKeywordConfig
    let pinKeyForNode: (OutlineBlockNode) -> String
    let onToggleDone: (OutlineBlockNode) -> Void
    let onSetKeyword: (OutlineBlockNode, String) -> Void
    let onSetPriority: (OutlineBlockNode, TaskPriority?) -> Void
    let onBeginEdit: (_ editID: String, _ node: OutlineBlockNode) -> Void
    let onEndEdit: (_ save: Bool) -> Void
    let onDelete: (_ node: OutlineBlockNode, _ includeChildren: Bool, _ onNeedsChildrenConfirm: ((Int) -> Void)?) -> Void
    var onSendToReminders: ((OutlineBlockNode, Date?) -> Void)? = nil
    var onOpenSource: (() -> Void)? = nil
    var onOpenWikiLink: ((WikiLink) -> Void)? = nil

    @MainActor
    static func forDiaryTask(
        parent: ObsidianTask,
        model: AppModel,
        obsidian: DiaryTaskState,
        pins: PinState,
        sourceColor: Color,
        onOpenSource: (() -> Void)?,
        onOpenWikiLink: ((WikiLink) -> Void)?
    ) -> OutlineMutationDelegate {
        let isAppleNotes = parent.origin == .appleNotes
        return OutlineMutationDelegate(
            editingNodeID: obsidian.editingTaskID,
            editIDForNode: { node in "\(parent.filePath):\(parent.lineIndex + 1 + node.lineOffset)" },
            editDraft: Binding(
                get: { obsidian.editDraft },
                set: { obsidian.editDraft = $0 }
            ),
            sourceLabel: { _ in "\(parent.origin.badgeLabel) · \(parent.fileName)" },
            sourceColor: sourceColor,
            editorSource: isAppleNotes ? .appleNotes : .obsidian,
            contextFilePath: isAppleNotes ? nil : parent.filePath,
            keywordConfig: obsidian.keywordConfig,
            pinKeyForNode: { node in ObsidianTask.makePinKey(filePath: parent.filePath, title: node.cleanTitle) },
            onToggleDone: { node in
                obsidian.toggle(node.asChildObsidianTask(parent: parent), source: model.diarySource)
            },
            onSetKeyword: { node, keyword in
                obsidian.setKeyword(node.asChildObsidianTask(parent: parent), to: keyword, source: model.diarySource)
            },
            onSetPriority: { node, priority in
                obsidian.setPriority(node.asChildObsidianTask(parent: parent), to: priority, source: model.diarySource)
            },
            onBeginEdit: { _, node in
                obsidian.beginEdit(node.asChildObsidianTask(parent: parent))
            },
            onEndEdit: { save in
                obsidian.endEdit(save: save, source: model.diarySource, pins: pins)
            },
            onDelete: { node, includeChildren, onConfirm in
                obsidian.delete(
                    node.asChildObsidianTask(parent: parent),
                    includeChildren: includeChildren,
                    source: model.diarySource,
                    pins: pins,
                    onNeedsChildrenConfirm: onConfirm
                )
            },
            onSendToReminders: { node, dueDate in
                model.sendImportantToReminders(title: node.cleanTitle, priority: node.priority, dueDate: dueDate)
            },
            onOpenSource: onOpenSource,
            onOpenWikiLink: isAppleNotes ? nil : onOpenWikiLink
        )
    }

    @MainActor
    static func forPipelineItem(
        parent: MarkdownPipelineItem,
        taskKey: String,
        model: AppModel,
        store: MarkdownPipelineState,
        spec: TabSpec,
        sourceColor: Color,
        onOpenSource: @escaping () -> Void
    ) -> OutlineMutationDelegate {
        let fileName = (parent.filePath as NSString).lastPathComponent
        let allowWiki = model.diarySource.isObsidian
        return OutlineMutationDelegate(
            editingNodeID: store.editingChild?.editID,
            editIDForNode: { node in "\(taskKey)#\(node.id)" },
            editDraft: Binding(
                get: { store.childEditDraft },
                set: { store.childEditDraft = $0 }
            ),
            sourceLabel: { _ in fileName },
            sourceColor: sourceColor,
            editorSource: .pipelineFile,
            contextFilePath: parent.filePath,
            keywordConfig: .default,
            pinKeyForNode: { node in ObsidianTask.makePinKey(filePath: parent.filePath, title: node.cleanTitle) },
            onToggleDone: { node in
                let targetDone = !node.isDone
                let restoreKw = node.isCheckbox ? "TODO" : (node.keyword ?? "TODO")
                store.mutateChild(
                    filePath: parent.filePath,
                    lineIndex: parent.lineIndex + 1 + node.lineOffset,
                    expectedRawLine: node.rawLine,
                    oldPinKey: ObsidianTask.makePinKey(filePath: parent.filePath, title: node.cleanTitle),
                    mutation: .toggleDone(toDone: targetDone, restoreKeyword: restoreKw),
                    spec: spec
                )
            },
            onSetKeyword: { node, keyword in
                store.mutateChild(
                    filePath: parent.filePath,
                    lineIndex: parent.lineIndex + 1 + node.lineOffset,
                    expectedRawLine: node.rawLine,
                    oldPinKey: ObsidianTask.makePinKey(filePath: parent.filePath, title: node.cleanTitle),
                    mutation: .setKeyword(keyword),
                    spec: spec
                )
            },
            onSetPriority: { node, priority in
                store.mutateChild(
                    filePath: parent.filePath,
                    lineIndex: parent.lineIndex + 1 + node.lineOffset,
                    expectedRawLine: node.rawLine,
                    oldPinKey: ObsidianTask.makePinKey(filePath: parent.filePath, title: node.cleanTitle),
                    mutation: .setPriority(priority),
                    spec: spec
                )
            },
            onBeginEdit: { editID, node in
                store.beginEditChild(editID: editID, parent: parent, node: node, spec: spec)
            },
            onEndEdit: { save in
                store.endEditChild(save: save, spec: spec)
            },
            onDelete: { node, includeChildren, onConfirm in
                store.mutateChild(
                    filePath: parent.filePath,
                    lineIndex: parent.lineIndex + 1 + node.lineOffset,
                    expectedRawLine: node.rawLine,
                    oldPinKey: ObsidianTask.makePinKey(filePath: parent.filePath, title: node.cleanTitle),
                    mutation: .delete(includeChildren: includeChildren),
                    spec: spec,
                    onNeedsChildrenConfirm: onConfirm
                )
            },
            onSendToReminders: { node, dueDate in
                model.sendImportantToReminders(title: node.cleanTitle, priority: node.priority, dueDate: dueDate)
            },
            onOpenSource: onOpenSource,
            onOpenWikiLink: allowWiki ? { link in model.openObsidianWikiLink(link) } : nil
        )
    }
}
