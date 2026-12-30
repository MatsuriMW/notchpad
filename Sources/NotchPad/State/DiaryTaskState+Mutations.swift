import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

extension DiaryTaskState {
    private func applyTaskUpdate(_ updated: ObsidianTask, source: DiarySourceConfig) {
        if editingTask?.id == updated.id {
            editingTask = updated
        }
        if let idx = tasks.firstIndex(where: { $0.id == updated.id }) {
            tasks[idx] = updated
        } else {
            refresh(source: source, force: true)
        }
    }

    func toggle(_ task: ObsidianTask, source: DiarySourceConfig) {
        writeNotice = nil
        let restoreKey = "\(task.filePath)::\(task.lineIndex)"
        let restoreKw: String
        if !task.isDone {
            let kw = task.isCheckbox || task.keyword.isEmpty ? "TODO" : task.keyword
            previousKeywords[restoreKey] = kw
            restoreKw = kw
        } else {
            restoreKw = previousKeywords[restoreKey] ?? "TODO"
        }

        Task {
            switch await backend(for: source).toggleDone(task: task, restoreKeyword: restoreKw, source: source) {
            case .success(let updated):
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    applyTaskUpdate(updated, source: source)
                }
            case .failure(let err):
                writeNotice = err.displayMessage(for: source)
                refresh(source: source, force: true)
            }
        }
    }

    func setKeyword(_ task: ObsidianTask, to keyword: String, source: DiarySourceConfig) {
        let normalized = keyword.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !normalized.isEmpty, (task.isCheckbox || task.keyword != normalized) else { return }
        writeNotice = nil
        Task {
            switch await backend(for: source).setKeyword(task: task, keyword: normalized, source: source) {
            case .success(let updated):
                withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                    applyTaskUpdate(updated, source: source)
                }
            case .failure(let err):
                writeNotice = err.displayMessage(for: source)
                refresh(source: source, force: true)
            }
        }
    }

    func setPriority(_ task: ObsidianTask, to priority: TaskPriority?, source: DiarySourceConfig) {
        guard task.priority != priority else { return }
        writeNotice = nil
        Task {
            switch await backend(for: source).setPriority(task: task, priority: priority, source: source) {
            case .success(let updated):
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    applyTaskUpdate(updated, source: source)
                }
            case .failure(let err):
                writeNotice = err.displayMessage(for: source)
                refresh(source: source, force: true)
            }
        }
    }

    func append(
        _ title: String,
        priority: TaskPriority?,
        source: DiarySourceConfig,
        keyword: String = "TODO",
        onSuccess: (() -> Void)? = nil,
        onFailure: ((String) -> Void)? = nil
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        writeNotice = nil
        Task {
            switch await backend(for: source).appendTask(source: source, title: trimmed, priority: priority, keyword: keyword) {
            case .success(let created):
                withAnimation(.snappy) {
                    tasks.insert(created, at: 0)
                }
                refresh(source: source, force: true)
                onSuccess?()
            case .failure(let err):
                let msg = err.displayMessage(for: source)
                writeNotice = msg
                onFailure?(msg)
            }
        }
    }

    func appendOutline(
        _ rawText: String,
        priority: TaskPriority?,
        targetDay: CaptureTargetDay,
        source: DiarySourceConfig,
        keyword: String = "TODO",
        onResult: ((Result<Int, BackendError>) -> Void)? = nil
    ) {
        guard !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        writeNotice = nil
        Task {
            switch await backend(for: source).appendOutline(
                source: source,
                rawText: rawText,
                priority: priority,
                keyword: keyword,
                dayOffset: targetDay.rawValue
            ) {
            case .success(let created):
                if targetDay == .today && !created.isEmpty {
                    withAnimation(.snappy) {
                        tasks.insert(contentsOf: created, at: 0)
                    }
                    refresh(source: source, force: true)
                }
                if created.isEmpty {
                    let msg = L.s("待办内容不能为空", "Task content cannot be empty")
                    writeNotice = msg
                    onResult?(.failure(BackendError(message: msg)))
                } else {
                    onResult?(.success(created.count))
                }
            case .failure(let err):
                let msg = err.displayMessage(for: source)
                writeNotice = msg
                onResult?(.failure(BackendError(message: msg)))
            }
        }
    }

    func moveToTomorrow(
        _ task: ObsidianTask,
        source: DiarySourceConfig,
        pins: PinState,
        onResult: ((Result<Int, BackendError>) -> Void)? = nil
    ) {
        writeNotice = nil
        Task {
            switch await backend(for: source).moveToTomorrow(task: task, source: source) {
            case .success(let moved):
                if editingTaskID == task.id {
                    editingTaskID = nil
                    editingTask = nil
                    onEditingChanged(false)
                }
                let newPinKey = ObsidianTask.makePinKey(filePath: moved.targetFilePath, title: task.title)
                pins.unpin(task.pinKey)
                onTaskMovedKey(task.pinKey, newPinKey)
                withAnimation(.snappy) {
                    tasks.removeAll { $0.id == task.id }
                }
                refresh(source: source, force: true)
                onResult?(.success(moved.movedLineCount))
            case .failure(let err):
                let msg = err.displayMessage(for: source)
                writeNotice = msg
                refresh(source: source, force: true)
                onResult?(.failure(BackendError(message: msg)))
            }
        }
    }

    func beginEdit(_ task: ObsidianTask) {
        onBeginEdit()
        onMakeKey()
        editDraft = task.rawTitle
        editingTask = task
        editingTaskID = task.id
        onEditingChanged(true)
    }

    func endEdit(save: Bool, source: DiarySourceConfig, pins: PinState) {
        guard let id = editingTaskID else { return }
        let target = tasks.first(where: { $0.id == id }) ?? editingTask
        editingTaskID = nil
        editingTask = nil
        onEditingChanged(false)
        guard save, let task = target else { return }
        updateTitle(task, to: editDraft, source: source, pins: pins)
    }

    func updateTitle(_ task: ObsidianTask, to newTitle: String, source: DiarySourceConfig, pins: PinState) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != task.rawTitle else { return }
        writeNotice = nil
        Task {
            switch await backend(for: source).updateTitle(task: task, newTitle: trimmed, source: source) {
            case .success(let updated):
                pins.renameKey(from: task.pinKey, to: updated.pinKey)
                onTaskKeyRenamed(task.pinKey, updated.pinKey)
                withAnimation(.easeOut(duration: 0.16)) {
                    applyTaskUpdate(updated, source: source)
                }
            case .failure(let err):
                writeNotice = err.displayMessage(for: source)
                refresh(source: source, force: true)
            }
        }
    }

    func delete(
        _ task: ObsidianTask,
        includeChildren: Bool,
        source: DiarySourceConfig,
        pins: PinState,
        onNeedsChildrenConfirm: ((Int) -> Void)? = nil
    ) {
        writeNotice = nil
        Task {
            switch await backend(for: source).delete(task: task, includeChildren: includeChildren, source: source) {
            case .success:
                if editingTaskID == task.id {
                    editingTaskID = nil
                    editingTask = nil
                    onEditingChanged(false)
                }
                pins.unpin(task.pinKey)
                onTaskKeyRemoved(task.pinKey)
                withAnimation(.snappy) {
                    tasks.removeAll { $0.id == task.id }
                }
                refresh(source: source, force: true)
            case .failure(.hasChildren(let count)):
                onNeedsChildrenConfirm?(count)
            case .failure(let err):
                writeNotice = err.displayMessage(for: source)
                refresh(source: source, force: true)
            }
        }
    }

    func open(_ task: ObsidianTask, source: DiarySourceConfig, demo: Bool, collapse: () -> Void) {
        guard !demo else { return }
        collapse()
        backend(for: source).open(task: task, source: source)
    }

    func openWikiLink(_ link: WikiLink, source: DiarySourceConfig, demo: Bool, collapse: () -> Void) {
        guard !demo, source.isObsidian else { return }
        collapse()
        backend(for: source).openWikiLink(link, source: source)
    }
}
