import AppKit
import SwiftUI

/// Apple 备忘录（Jots）领域状态。
@MainActor
final class NotesState: ObservableObject {
    @Published var jots: [String: [Jot]] = [:]
    @Published var state: SourceState = .idle
    @Published var focusTick = 0

    private let backend: JotBackend
    private var lastLoad: [String: Date] = [:]

    init(backend: JotBackend) {
        self.backend = backend
    }

    func refresh(folder: String, force: Bool = false) {
        guard force || Date().timeIntervalSince(lastLoad[folder] ?? .distantPast) > 15 else { return }
        lastLoad[folder] = Date()
        Task {
            switch await backend.list(folder: folder) {
            case .success(let list):
                withAnimation(.easeOut(duration: 0.2)) {
                    jots[folder] = list.sorted { lhs, rhs in
                        if lhs.date != rhs.date { return lhs.date > rhs.date }
                        return lhs.id < rhs.id
                    }
                }
                state = .ready
            case .failure(let e):
                state = e.denied ? .denied : .failed(e.message)
            }
        }
    }

    func add(_ text: String, folder: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let pending = Jot(id: "pending-\(UUID().uuidString)", text: t, date: Date())
        withAnimation(.snappy) { jots[folder, default: []].insert(pending, at: 0) }
        Task {
            if case .failure(let e) = await backend.add(t, folder: folder) {
                state = e.denied ? .denied : .failed(e.message)
                jots[folder]?.removeAll { $0.id == pending.id }
                return
            }
            refresh(folder: folder, force: true)
        }
    }

    func open(_ jot: Jot, collapse: () -> Void) {
        guard !jot.id.hasPrefix("pending-") else { return }
        collapse()
        Task { await backend.open(id: jot.id) }
    }

    func delete(_ jot: Jot, folder: String) {
        withAnimation(.snappy) { jots[folder]?.removeAll { $0.id == jot.id } }
        Task { await backend.delete(id: jot.id) }
    }

    func dictate(makeKey: () -> Void) {
        makeKey()
        focusTick += 1
        Task {
            try? await Task.sleep(for: .milliseconds(180))
            NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil)
        }
    }
}
