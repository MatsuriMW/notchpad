import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Todo percentage progress state persisted locally by stable `pinKey` for both Obsidian and Reminders items.
@MainActor
final class TodoProgressState: ObservableObject {
    @Published private(set) var progressByKey: [String: Int] = [:]
    @Published private(set) var editingKey: String?

    var onMakeKey: () -> Void = {}
    var onEditingChanged: (Bool) -> Void = { _ in }
    var onBeginEdit: () -> Void = {}

    private let cache: DiskSnapshotCache<[String: Int]>?
    private var dirtyPreviewKeys: Set<String> = []

    init(demo: Bool) {
        if demo {
            cache = nil
            let primaryTitle = L.s(
                "优化 刘海记 的编辑体验与 Outline Sidebar 双链展示",
                "Polish NotchPad editing and Outline Sidebar links"
            )
            let secondaryTitle = L.s(
                "对照 HIG 排版指南 调整 Theme.swift:18 与 SPEC.md",
                "Align Theme.swift:18 and SPEC.md with HIG Typography"
            )
            progressByKey = [
                ObsidianTask.makePinKey(filePath: "/demo/2026_12_23.md", title: primaryTitle): 65,
                ObsidianTask.makePinKey(filePath: "/demo/2026_12_23.md", title: secondaryTitle): 30,
            ]
        } else {
            let store = DiskSnapshotCache<[String: Int]>(
                fileURL: ConfigStore.dir.appendingPathComponent("todo-progress.json")
            )
            cache = store
            progressByKey = TodoProgress.sanitizedMap(store.load()?.value ?? [:])
        }
    }

    func progress(for key: String) -> Int? {
        progressByKey[key]
    }

    func setProgress(_ value: Int?, for key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized = value.map(TodoProgress.clamp)
        guard progressByKey[trimmed] != normalized else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            if let normalized {
                progressByKey[trimmed] = normalized
            } else {
                progressByKey.removeValue(forKey: trimmed)
            }
        }
        persist()
    }

    /// Live slider preview in memory without disk writes during 60fps dragging.
    func previewProgress(_ value: Int, for key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized = TodoProgress.clamp(value)
        guard progressByKey[trimmed] != normalized else { return }
        progressByKey[trimmed] = normalized
        dirtyPreviewKeys.insert(trimmed)
    }

    /// Unconditionally persists the final slider value when dragging finishes or user clears.
    func commitProgress(_ value: Int?, for key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized = value.map(TodoProgress.clamp)
        let changed = progressByKey[trimmed] != normalized
        let hadPendingPreview = dirtyPreviewKeys.remove(trimmed) != nil
        if let normalized {
            progressByKey[trimmed] = normalized
        } else {
            progressByKey.removeValue(forKey: trimmed)
        }
        if changed || hadPendingPreview {
            persist()
        }
    }

    func flushPendingPreview() {
        guard !dirtyPreviewKeys.isEmpty else { return }
        persist()
    }

    func toggleAdjusting(for key: String) {
        if editingKey == key {
            endCustomEdit()
        } else {
            beginCustomEdit(for: key)
        }
    }

    func clear(_ key: String) {
        guard progressByKey[key] != nil else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            _ = progressByKey.removeValue(forKey: key)
        }
        if editingKey == key {
            endCustomEdit()
        }
        persist()
    }

    func renameKey(from oldKey: String, to newKey: String) {
        guard oldKey != newKey, let value = progressByKey[oldKey] else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            progressByKey.removeValue(forKey: oldKey)
            progressByKey[newKey] = value
        }
        if editingKey == oldKey {
            editingKey = newKey
        }
        persist()
    }

    func beginCustomEdit(for key: String) {
        flushPendingPreview()
        onBeginEdit()
        onMakeKey()
        withAnimation(.easeOut(duration: 0.14)) {
            editingKey = key
        }
        onEditingChanged(true)
    }

    func endCustomEdit() {
        flushPendingPreview()
        guard editingKey != nil else { return }
        withAnimation(.easeOut(duration: 0.12)) {
            editingKey = nil
        }
        onEditingChanged(false)
    }

    private func persist() {
        dirtyPreviewKeys.removeAll()
        cache?.save(progressByKey)
    }
}
