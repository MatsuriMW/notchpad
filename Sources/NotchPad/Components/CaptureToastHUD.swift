import AppKit
import Foundation

/// Lightweight floating HUD toast shown on the active mouse screen after quick-capture submit collapses the panel.
@MainActor
final class CaptureToastHUD {
    static let shared = CaptureToastHUD()

    private let panel: NSPanel
    private let label: NSTextField
    private var dismissTask: Task<Void, Never>?

    private init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 44),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.appearance = NSAppearance(named: .darkAqua)

        let bg = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 320, height: 44))
        bg.material = .hudWindow
        bg.state = .active
        bg.blendingMode = .behindWindow
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 10
        bg.layer?.masksToBounds = true
        bg.layer?.borderWidth = 0.5
        bg.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        bg.autoresizingMask = [.width, .height]

        label = NSTextField(wrappingLabelWithString: "")
        label.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        label.textColor = NSColor.white.withAlphaComponent(0.92)
        label.alignment = .center
        label.maximumNumberOfLines = 3
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false

        bg.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -16),
            label.topAnchor.constraint(equalTo: bg.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: bg.bottomAnchor, constant: -10),
            bg.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
        ])

        panel.contentView = bg
    }

    func setSharingType(_ type: NSWindow.SharingType) {
        panel.sharingType = type
    }

    func show(_ message: String, isError: Bool = false) {
        dismissTask?.cancel()
        label.stringValue = message
        label.textColor = isError ? NSColor.systemPink : NSColor.white.withAlphaComponent(0.92)
        let fitting = label.fittingSize
        let width = min(max(fitting.width + 34, 148), 440)
        let height = max(fitting.height + 20, 38)
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let origin = NSPoint(x: round(vf.midX - width / 2), y: round(vf.maxY - height - 28))
        panel.setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: true)
        panel.orderFrontRegardless()

        let duration: Duration = isError ? .milliseconds(3200) : .milliseconds(1600)
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.panel.orderOut(nil)
        }
    }
}
