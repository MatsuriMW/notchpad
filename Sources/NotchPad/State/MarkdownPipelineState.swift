import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Markdown 文件绑定流水线（Ideas）的领域状态。
@MainActor
final class MarkdownPipelineState: ObservableObject {
    @Published var itemsByFile: [String: [MarkdownPipelineItem]] = [:]
    @Published var sectionHeadingsByFile: [String: [String]] = [:]
    @Published var stateByFile: [String: SourceState] = [:]
    @Published var writeNotice: String?
    @Published var editingItemID: String?
    @Published var editDraft = ""
    @Published var editingChild: PipelineChildEditTarget?
    @Published var childEditDraft = ""
    @Published var selectedMonthByTemplate: [String: PipelineMonthPeriod] = [:]

    var titleDragActive = false
    var dragging: (item: MarkdownPipelineItem, at: Date)?

    var onMakeKey: () -> Void = {}
    var onEditingChanged: (Bool) -> Void = { _ in }
    var onBeginEdit: () -> Void = {}
    var onChildKeyRenamed: (_ oldKey: String, _ newKey: String) -> Void = { _, _ in }
    var onChildKeyRemoved: (String) -> Void = { _ in }

    let backend: MarkdownPipelineBackend
    var lastLoad: [String: Date] = [:]
    private var watcher: MarkdownPipelineWatcher?
    private var watchedSpecs: [String: TabSpec] = [:]

    init(backend: MarkdownPipelineBackend) {
        self.backend = backend
    }

    func items(for filePath: String) -> [MarkdownPipelineItem] {
        itemsByFile[filePath] ?? []
    }

    func visibleOpenItems(for filePath: String) -> [MarkdownPipelineItem] {
        items(for: filePath).filter { !$0.isDone && !$0.isExcluded }
    }

    func sectionHeadings(for filePath: String) -> [String] {
        sectionHeadingsByFile[filePath] ?? []
    }

    func state(for filePath: String) -> SourceState {
        stateByFile[filePath] ?? .idle
    }

    func openItems(for filePath: String, stageIndex: Int) -> [MarkdownPipelineItem] {
        items(for: filePath).filter { !$0.isDone && !$0.isExcluded && $0.stageIndex == stageIndex }
    }

    func doneItems(for filePath: String, limit: Int? = 10) -> [MarkdownPipelineItem] {
        let done = Array(items(for: filePath).filter { $0.isDone && !$0.isExcluded }.reversed())
        return limit.map { Array(done.prefix(max(0, $0))) } ?? done
    }

    func updateWatchers(targets: [(filePath: String, spec: TabSpec)], demo: Bool) {
        guard !demo, !targets.isEmpty else {
            watchedSpecs.removeAll()
            watcher?.stop()
            return
        }
        var next: [String: TabSpec] = [:]
        for target in targets {
            let std = URL(fileURLWithPath: target.filePath).standardizedFileURL.path
            next[std] = target.spec
        }
        watchedSpecs = next
        if watcher == nil {
            watcher = MarkdownPipelineWatcher { [weak self] changedPath in
                guard let self, let spec = self.watchedSpecs[changedPath] else { return }
                self.refresh(filePath: changedPath, spec: spec, force: true)
            }
        }
        watcher?.update(filePaths: Array(next.keys))
    }

    func refresh(filePath: String, spec: TabSpec, month: PipelineMonthPeriod? = nil, boundary: DayBoundary = .midnight, force: Bool = false) {
        guard force || Date().timeIntervalSince(lastLoad[filePath] ?? .distantPast) > 1.5 else { return }
        lastLoad[filePath] = Date()
        let config = spec.markdownPipelineConfig(for: month, boundary: boundary)
        Task {
            switch await backend.load(filePath: filePath, config: config) {
            case .success(let doc):
                withAnimation(.easeOut(duration: 0.18)) {
                    applyDocument(doc, for: filePath)
                    stateByFile[filePath] = .ready
                }
            case .failure(let err):
                stateByFile[filePath] = .failed(err.localizedMessage)
            }
        }
    }

    func add(_ title: String, filePath: String, spec: TabSpec, stageIndex: Int = 0, targetSection: String? = nil, month: PipelineMonthPeriod? = nil, boundary: DayBoundary = .midnight) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        writeNotice = nil
        let config = spec.markdownPipelineConfig(for: month, boundary: boundary)
        Task {
            switch await backend.append(filePath: filePath, title: trimmed, stageIndex: stageIndex, targetSection: targetSection, config: config) {
            case .success(let doc):
                withAnimation(.snappy) {
                    applyDocument(doc, for: filePath)
                    stateByFile[filePath] = .ready
                }
                lastLoad[filePath] = Date()
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(filePath: filePath, spec: spec, month: month, boundary: boundary, force: true)
            }
        }
    }

    func appendOutline(
        _ rawText: String,
        filePath: String,
        spec: TabSpec,
        stageIndex: Int = 0,
        targetSection: String? = nil,
        month: PipelineMonthPeriod? = nil,
        boundary: DayBoundary = .midnight,
        completion: ((Result<Int, MarkdownPipelineError>) -> Void)? = nil
    ) {
        let cleaned = rawText.replacingOccurrences(of: "\u{200B}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        writeNotice = nil
        let config = spec.markdownPipelineConfig(for: month, boundary: boundary)
        Task {
            switch await backend.appendOutline(filePath: filePath, rawText: rawText, stageIndex: stageIndex, targetSection: targetSection, config: config) {
            case .success(let payload):
                withAnimation(.snappy) {
                    applyDocument(payload.document, for: filePath)
                    stateByFile[filePath] = .ready
                }
                lastLoad[filePath] = Date()
                completion?(.success(payload.addedCount))
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(filePath: filePath, spec: spec, month: month, boundary: boundary, force: true)
                completion?(.failure(err))
            }
        }
    }

    func appendChildLine(
        _ item: MarkdownPipelineItem,
        childText: String,
        spec: TabSpec,
        month: PipelineMonthPeriod? = nil,
        boundary: DayBoundary = .midnight,
        completion: ((Result<[MarkdownPipelineItem], MarkdownPipelineError>) -> Void)? = nil
    ) {
        writeNotice = nil
        let config = spec.markdownPipelineConfig(for: month, boundary: boundary)
        Task {
            switch await backend.appendChildLine(item: item, childText: childText, config: config) {
            case .success(let doc):
                withAnimation(.easeOut(duration: 0.16)) {
                    applyDocument(doc, for: item.filePath)
                }
                lastLoad[item.filePath] = Date()
                completion?(.success(doc.items))
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(filePath: item.filePath, spec: spec, month: month, boundary: boundary, force: true)
                completion?(.failure(err))
            }
        }
    }

    func advance(_ item: MarkdownPipelineItem, spec: TabSpec, month: PipelineMonthPeriod? = nil, boundary: DayBoundary = .midnight) {
        if spec.resolvedPipelineMode == .checklist {
            place(item, toStageIndex: item.isDone ? 0 : nil, toDone: !item.isDone, spec: spec, month: month, boundary: boundary)
            return
        }
        let count = spec.pipelineStages.count
        if item.isDone {
            place(item, toStageIndex: max(0, count - 1), toDone: false, spec: spec, month: month, boundary: boundary)
        } else if let current = item.stageIndex, current + 1 < count {
            place(item, toStageIndex: current + 1, toDone: false, spec: spec, month: month, boundary: boundary)
        } else {
            place(item, toStageIndex: nil, toDone: true, spec: spec, month: month, boundary: boundary)
        }
    }

    func place(_ item: MarkdownPipelineItem, toStageIndex: Int?, toDone: Bool, spec: TabSpec, month: PipelineMonthPeriod? = nil, boundary: DayBoundary = .midnight) {
        writeNotice = nil
        let config = spec.markdownPipelineConfig(for: month, boundary: boundary)
        Task {
            switch await backend.move(item: item, toStageIndex: toStageIndex, toDone: toDone, config: config) {
            case .success(let doc):
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    applyDocument(doc, for: item.filePath)
                }
                lastLoad[item.filePath] = Date()
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(filePath: item.filePath, spec: spec, month: month, boundary: boundary, force: true)
            }
        }
    }

    func beginEdit(_ item: MarkdownPipelineItem, spec: TabSpec? = nil) {
        endEdit(save: true, spec: spec)
        onBeginEdit()
        onMakeKey()
        editDraft = item.rawTitle
        editingItemID = item.id
        onEditingChanged(true)
    }

    func endEdit(save: Bool, spec: TabSpec?) {
        if editingChild != nil {
            endEditChild(save: save, spec: spec)
        }
        guard let id = editingItemID else { return }
        editingItemID = nil
        onEditingChanged(false)
        guard save, let spec else { return }
        let allItems = itemsByFile.values.lazy.flatMap { $0 }
        guard let item = allItems.first(where: { $0.id == id }) else { return }
        rename(item, to: editDraft, spec: spec)
    }

    func rename(_ item: MarkdownPipelineItem, to newTitle: String, spec: TabSpec, month: PipelineMonthPeriod? = nil, boundary: DayBoundary = .midnight) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != item.rawTitle else { return }
        writeNotice = nil
        let config = spec.markdownPipelineConfig(for: month, boundary: boundary)
        Task {
            switch await backend.updateTitle(item: item, newTitle: trimmed, config: config) {
            case .success(let doc):
                withAnimation(.easeOut(duration: 0.16)) {
                    applyDocument(doc, for: item.filePath)
                }
                lastLoad[item.filePath] = Date()
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(filePath: item.filePath, spec: spec, month: month, boundary: boundary, force: true)
            }
        }
    }

    func delete(_ item: MarkdownPipelineItem, spec: TabSpec, month: PipelineMonthPeriod? = nil, boundary: DayBoundary = .midnight) {
        if editingItemID == item.id {
            editingItemID = nil
            onEditingChanged(false)
        }
        writeNotice = nil
        let config = spec.markdownPipelineConfig(for: month, boundary: boundary)
        Task {
            switch await backend.delete(item: item, config: config) {
            case .success(let doc):
                withAnimation(.snappy) {
                    applyDocument(doc, for: item.filePath)
                }
                lastLoad[item.filePath] = Date()
            case .failure(let err):
                writeNotice = err.localizedMessage
                refresh(filePath: item.filePath, spec: spec, month: month, boundary: boundary, force: true)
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

    func drop(onStage stageIndex: Int, filePath: String, spec: TabSpec, month: PipelineMonthPeriod? = nil, boundary: DayBoundary = .midnight) -> Bool {
        guard let item = takeDragged(matchingFile: filePath) else { return false }
        place(item, toStageIndex: stageIndex, toDone: false, spec: spec, month: month, boundary: boundary)
        return true
    }

    func dropDone(filePath: String, spec: TabSpec, month: PipelineMonthPeriod? = nil, boundary: DayBoundary = .midnight) -> Bool {
        guard let item = takeDragged(matchingFile: filePath) else { return false }
        place(item, toStageIndex: nil, toDone: true, spec: spec, month: month, boundary: boundary)
        return true
    }

    func applyDocument(_ doc: MarkdownPipelineDocument, for filePath: String) {
        itemsByFile[filePath] = doc.items
        sectionHeadingsByFile[filePath] = doc.sectionHeadings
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
