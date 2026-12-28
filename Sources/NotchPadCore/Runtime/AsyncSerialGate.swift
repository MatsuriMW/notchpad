import Foundation

/// FIFO async mutex for serializing multi-step read-modify-write operations across `await` suspension points.
public actor AsyncSerialGate {
    private var isLocked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init() {}

    public func run<T: Sendable>(_ operation: @Sendable () async throws -> T) async rethrows -> T {
        await acquire()
        defer { release() }
        return try await operation()
    }

    private func acquire() async {
        if !isLocked {
            isLocked = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    private func release() {
        if waiters.isEmpty {
            isLocked = false
        } else {
            // Keep `isLocked = true` across handoff so newly arriving callers cannot barge ahead of waiters.
            let next = waiters.removeFirst()
            next.resume()
        }
    }
}
