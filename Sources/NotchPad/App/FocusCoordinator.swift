import AppKit
import Foundation

/// Tracks the previously focused application so hotkey/Esc/submit dismissals return focus cleanly,
/// while global clicks in another app never steal focus back.
@MainActor
final class FocusCoordinator {
    private var previousApp: NSRunningApplication?
    private var pendingRestoreTask: Task<Void, Never>?

    func recordPreviousApp() {
        let myPID = ProcessInfo.processInfo.processIdentifier
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != myPID {
            previousApp = front
        }
    }

    func activatePanelForHotKey(_ panel: NSPanel) {
        cancelPendingRestore()
        recordPreviousApp()
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
    }

    func cancelPendingRestore() {
        pendingRestoreTask?.cancel()
        pendingRestoreTask = nil
    }

    func discardPendingRestore() {
        cancelPendingRestore()
        previousApp = nil
    }

    func restorePreviousAppAfterCollapse(shouldRestore: Bool) {
        cancelPendingRestore()
        let prev = previousApp
        previousApp = nil
        guard shouldRestore, let prev, !prev.isTerminated else { return }
        pendingRestoreTask = Task { [weak prev] in
            try? await Task.sleep(for: .milliseconds(12))
            guard !Task.isCancelled, NSApp.isActive, let prev, !prev.isTerminated else { return }
            prev.activate()
        }
    }
}
