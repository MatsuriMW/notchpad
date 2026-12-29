import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Markdown 文件绑定流水线（Ideas）的领域状态。
@MainActor
final class MarkdownPipelineState: ObservableObject {
    @Published var itemsByFile: [String: [MarkdownPipelineItem]] = [:]
    @Published var stateByFile: [String: SourceState] = [:]
    @Published var writeNotice: String?
    @Published var editingItemID: String?
    @Published var editDraft = ""

    var titleDragActive = false
    var dragging: (item: MarkdownPipelineItem, at: Date)?

    var onMakeKey: () -> Void = {}
    var onEditingChanged: (Bool) -> Void = { _ in }
    var onBeginEdit: () -> Void = {}

    private let backend: MarkdownPipelineBackend
    private var lastLoad: [String: Date] = [:]

    init(backend: MarkdownPipelineBackend) {
        self.backend = backend
    }

    func items(for filePath: String) -> [MarkdownPipelineItem] {
        itemsByFile[filePath] ?? []
    }

    func state(for filePath: String) -> SourceState {
        stateByFile[filePath] ?? .idle
    }

    func openItems(for filePath: String, stageIndex: Int) -> [MarkdownPipelineItem] {
        items(for: filePath).filter { !$0.isDone && $0.stageIndex == stageIndex }
    }

    func doneItems(for filePath: String, limit: Int? = 10) -> [MarkdownPipelineItem] {
        let done = Array(items(for: filePath).filter(\.isDone).reversed())
        return limit.map { Array(done.prefix(max(0, $0))) } ?? done
    }

    func refresh(filePath: String, spec: TabSpec, force: Bool = false) {
        guard force || Date().timeIntervalSince(lastLoad[filePath] ?? .distantPast) > 1.5 else { return }
        lastLoad[filePath] = Date()
        let stages = spec.pipelineStages
        let doneTitle = spec.resolvedDoneTitle
        Task {
            switch await backend.load(filePath: filePath, stages: stages, doneTitle: doneTitle) {
            case .success(let loaded):
                withAnimation(.easeOut(duration: 0.18)) {
                    itemsByFile[filePath] = loaded
                    stateByFile[filePath] = .ready
                }
            case .failure(let err):
                stateByFile[filePath] = .failed(err.localizedMessage)
            }
        }
    }

    func add(_ title: String, filePath: String, spec: TabSpec, stageIndex: Int = 0) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        writeNotice = nil
        let stages = spec.pipelineStages
        let doneTitle = spec.resolvedDoneTitle
        Task {
            switch await backend.append(filePath: filePath, title: trimmed, stageIndex: stageIndex, stages: stages, doneTitle: doneTitle) {
            case .success(let updated):
                withAnimation(.snappy) {
                    itemsByFile[filePath] = updated
                    stateByFile[filePath] = .ready
                }
                lastLoad[filePath] = Date()
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(filePath: filePath, spec: spec, force: true)
            }
        }
    }

    func appendOutline(
        _ rawText: String,
        filePath: String,
        spec: TabSpec,
        stageIndex: Int = 0,
        completion: ((Result<Int, MarkdownPipelineError>) -> Void)? = nil
    ) {
        let cleaned = rawText.replacingOccurrences(of: "\u{200B}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        writeNotice = nil
        let stages = spec.pipelineStages
        let doneTitle = spec.resolvedDoneTitle
        Task {
            switch await backend.appendOutline(filePath: filePath, rawText: rawText, stageIndex: stageIndex, stages: stages, doneTitle: doneTitle) {
            case .success(let payload):
                withAnimation(.snappy) {
                    itemsByFile[filePath] = payload.items
                    stateByFile[filePath] = .ready
                }
                lastLoad[filePath] = Date()
                completion?(.success(payload.addedCount))
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(filePath: filePath, spec: spec, force: true)
                completion?(.failure(err))
            }
        }
    }

    func advance(_ item: MarkdownPipelineItem, spec: TabSpec) {
        let count = spec.pipelineStages.count
        if item.isDone {
            place(item, toStageIndex: max(0, count - 1), toDone: false, spec: spec)
        } else if let current = item.stageIndex, current + 1 < count {
            place(item, toStageIndex: current + 1, toDone: false, spec: spec)
        } else {
            place(item, toStageIndex: nil, toDone: true, spec: spec)
        }
    }

    func place(_ item: MarkdownPipelineItem, toStageIndex: Int?, toDone: Bool, spec: TabSpec) {
        writeNotice = nil
        let stages = spec.pipelineStages
        let doneTitle = spec.resolvedDoneTitle
        Task {
            switch await backend.move(item: item, toStageIndex: toStageIndex, toDone: toDone, stages: stages, doneTitle: doneTitle) {
            case .success(let updated):
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    itemsByFile[item.filePath] = updated
                }
                lastLoad[item.filePath] = Date()
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(filePath: item.filePath, spec: spec, force: true)
            }
        }
    }

    func beginEdit(_ item: MarkdownPipelineItem, spec: TabSpec? = nil) {
        // Save any previously edited item before notifying the coordinator for this session.
        endEdit(save: true, spec: spec)
        onBeginEdit()
        onMakeKey()
        editDraft = item.rawTitle
        editingItemID = item.id
        onEditingChanged(true)
    }

    func endEdit(save: Bool, spec: TabSpec?) {
        guard let id = editingItemID else { return }
        editingItemID = nil
        onEditingChanged(false)
        guard save, let spec else { return }
        let allItems = itemsByFile.values.lazy.flatMap { $0 }
        guard let item = allItems.first(where: { $0.id == id }) else { return }
        rename(item, to: editDraft, spec: spec)
    }

    func rename(_ item: MarkdownPipelineItem, to newTitle: String, spec: TabSpec) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != item.rawTitle else { return }
        writeNotice = nil
        let stages = spec.pipelineStages
        let doneTitle = spec.resolvedDoneTitle
        Task {
            switch await backend.updateTitle(item: item, newTitle: trimmed, stages: stages, doneTitle: doneTitle) {
            case .success(let updated):
                withAnimation(.easeOut(duration: 0.16)) {
                    itemsByFile[item.filePath] = updated
                }
                lastLoad[item.filePath] = Date()
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(filePath: item.filePath, spec: spec, force: true)
            }
        }
    }

    func delete(_ item: MarkdownPipelineItem, spec: TabSpec) {
        if editingItemID == item.id {
            editingItemID = nil
            onEditingChanged(false)
        }
        writeNotice = nil
        let stages = spec.pipelineStages
        let doneTitle = spec.resolvedDoneTitle
        Task {
            switch await backend.delete(item: item, stages: stages, doneTitle: doneTitle) {
            case .success(let updated):
                withAnimation(.snappy) {
                    itemsByFile[item.filePath] = updated
                }
                lastLoad[item.filePath] = Date()
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(filePath: item.filePath, spec: spec, force: true)
            }
        }
    }

    // MARK: 拖拽

    func beginDrag(_ item: MarkdownPipelineItem) {
        dragging = (item, Date())
    }

    func clearDrag() {
        dragging = nil
        titleDragActive = false
    }

    func drop(onStage stageIndex: Int, filePath: String, spec: TabSpec) -> Bool {
        guard let item = takeDragged(matchingFile: filePath) else { return false }
        place(item, toStageIndex: stageIndex, toDone: false, spec: spec)
        return true
    }

    func dropDone(filePath: String, spec: TabSpec) -> Bool {
        guard let item = takeDragged(matchingFile: filePath) else { return false }
        place(item, toStageIndex: nil, toDone: true, spec: spec)
        return true
    }

    private func takeDragged(matchingFile filePath: String) -> MarkdownPipelineItem? {
        defer { dragging = nil }
        guard let d = dragging,
              Date().timeIntervalSince(d.at) < 60,
              d.item.filePath == filePath
        else { return nil }
        return d.item
    }
}
