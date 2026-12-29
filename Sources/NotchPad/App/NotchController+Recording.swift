import AppKit
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

enum NotchRetentionMode: Equatable {
    case hover
    case pinned
    case cueLocked
}

extension NotchController {
    func wireRecordingCallbacks() {
        model.recordingCue.onCueStateChanged = { [weak self] active in
            guard let self else { return }
            if active {
                self.expandTask?.cancel(); self.expandTask = nil
                self.collapseTask?.cancel(); self.collapseTask = nil
                self.retentionMode = .cueLocked
                self.expand(pin: false, makeKey: false)
            } else if self.retentionMode == .cueLocked {
                self.retentionMode = .hover
                self.collapse(force: true, restoreFocus: false)
            }
        }
        model.recordingCue.onShieldChanged = { [weak self] enabled in
            self?.syncRecordingSharingType(shieldEnabled: enabled)
        }
        syncRecordingSharingType(shieldEnabled: model.recordingCue.shieldEnabled)
    }

    func syncRecordingSharingType(shieldEnabled: Bool) {
        let sharing: NSWindow.SharingType = shieldEnabled ? .none : .readOnly
        panel.sharingType = sharing
        CaptureToastHUD.shared.setSharingType(sharing)
        if shieldEnabled && !model.expanded {
            expandTask?.cancel()
            expandTask = nil
        }
    }

    func handleCueKey(_ event: NSEvent) -> Bool {
        guard model.recordingCue.activeCue != nil else { return false }
        let isEditingText = (panel.firstResponder as? NSTextView) != nil
        if isEditingText {
            if let tv = panel.firstResponder as? NSTextView, tv.hasMarkedText() {
                return false
            }
            if event.keyCode == 53 { // Esc leaves text field and exits cue
                panel.makeFirstResponder(nil)
                model.clearFocus()
                model.recordingCue.stop()
                return true
            }
            return false
        }

        switch event.keyCode {
        case 53: // Esc
            model.recordingCue.stop()
            return true
        case 125, 49: // Down Arrow / Space
            model.recordingCue.stepNext()
            return true
        case 126: // Up Arrow
            model.recordingCue.stepPrevious()
            return true
        default:
            return false
        }
    }

    func handleIncomingURL(_ url: URL) {
        guard let action = NotchURLSchemeParser.parse(url) else { return }
        switch action {
        case .shield(let command):
            let next: Bool
            switch command {
            case .enable: next = true
            case .disable: next = false
            case .toggle: next = !model.recordingCue.shieldEnabled
            }
            model.recordingCue.setShield(next)
            syncRecordingSharingType(shieldEnabled: next)
            let msg = next
                ? L.s("演示/录制免打扰锁已开启", "Recording Shield enabled")
                : L.s("演示/录制免打扰锁已关闭", "Recording Shield disabled")
            CaptureToastHUD.shared.show(msg)

        case .toggle:
            if model.recordingCue.activeCue != nil {
                model.recordingCue.stop()
            } else {
                toggleFromHotKey()
            }

        case .selectTab(let name):
            let target = name.lowercased()
            guard let idx = model.visibleTabs.firstIndex(where: {
                $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == target
            }) else { return }
            if model.recordingCue.activeCue != nil {
                model.recordingCue.stop()
            }
            model.selectTab(idx)
            expand(pin: true, makeKey: false)

        case .stopCue:
            model.recordingCue.stop()
        }
    }
}
