import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Todo 置顶状态：按稳定 pinKey 存本地轻量 JSON（Obsidian 日记与 Apple 提醒事项共用）。
@MainActor
final class PinState: ObservableObject {
    @Published private(set) var pinnedAt: [String: Date] = [:]

    private let cache: DiskSnapshotCache<[String: Date]>?

    init(demo: Bool) {
        if demo {
            cache = nil
            pinnedAt = [ObsidianTask.makePinKey(filePath: "/demo/2026_12_23.md", title: "录一个视频介绍 outline sidebar 口播稿子"): Date()]
        } else {
            let store = DiskSnapshotCache<[String: Date]>(
                fileURL: ConfigStore.dir.appendingPathComponent("pinned-todos.json")
            )
            cache = store
            pinnedAt = store.load()?.value ?? [:]
        }
    }

    func isPinned(_ key: String) -> Bool {
        pinnedAt[key] != nil
    }

    func pinnedDate(_ key: String) -> Date? {
        pinnedAt[key]
    }

    func toggle(_ key: String) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            if pinnedAt[key] != nil {
                pinnedAt.removeValue(forKey: key)
            } else {
                pinnedAt[key] = Date()
            }
        }
        persist()
    }

    func unpin(_ key: String) {
        guard pinnedAt[key] != nil else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            _ = pinnedAt.removeValue(forKey: key)
        }
        persist()
    }

    func renameKey(from oldKey: String, to newKey: String) {
        guard oldKey != newKey, let timestamp = pinnedAt[oldKey] else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            pinnedAt.removeValue(forKey: oldKey)
            pinnedAt[newKey] = timestamp
        }
        persist()
    }

    private func persist() {
        cache?.saveAsync(pinnedAt)
    }
}
