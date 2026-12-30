import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 底层 AppKit 拖拽桥接

struct DropSection<Content: View>: View {
    let accent: Color
    let drop: () -> Bool
    @ViewBuilder let content: () -> Content

    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(.bottom, 2)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(accent.opacity(targeted ? 0.08 : 0))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(accent.opacity(targeted ? 0.45 : 0), lineWidth: 1))
            )
            .background(NativeDropRegistration(drop: drop, targetChanged: { targeted = $0 }))
            .contentShape(Rectangle())
            .onDrop(of: [UTType.plainText, UTType.utf8PlainText, UTType.text], isTargeted: $targeted) { _ in drop() }
            .animation(.easeOut(duration: 0.12), value: targeted)
    }
}

struct NativeDropRegistration: NSViewRepresentable {
    let drop: () -> Bool
    let targetChanged: (Bool) -> Void
    func makeNSView(context: Context) -> NativeDropArea {
        let view = NativeDropArea()
        NativeDropArea.areas.add(view)
        return view
    }
    func updateNSView(_ view: NativeDropArea, context: Context) {
        view.drop = drop
        view.targetChanged = targetChanged
    }
}

final class NativeDropArea: NSView {
    static let areas = NSHashTable<NativeDropArea>.weakObjects()
    var drop: () -> Bool = { false }
    var targetChanged: (Bool) -> Void = { _ in }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private static func target(at point: NSPoint?, in window: NSWindow?) -> NativeDropArea? {
        guard let point, let window else { return nil }
        let local = window.convertPoint(fromScreen: point)
        return areas.allObjects.first { area in
            area.window === window && !area.isHiddenOrHasHiddenAncestor &&
            area.bounds.intersection(area.visibleRect).contains(area.convert(local, from: nil))
        }
    }
    static func updateTarget(at point: NSPoint?, in window: NSWindow?) {
        let selected = target(at: point, in: window)
        for area in areas.allObjects { area.targetChanged(area === selected) }
    }
    static func drop(at point: NSPoint, in window: NSWindow?) {
        _ = target(at: point, in: window)?.drop()
    }
}

struct TitleHitArea: NSViewRepresentable {
    let text: String
    var onClick: (() -> Void)? = nil
    var onDoubleClick: (() -> Void)? = nil
    let onDragStart: () -> Void
    let onDragEnd: () -> Void

    func makeNSView(context: Context) -> TitleHitView { TitleHitView() }

    func updateNSView(_ view: TitleHitView, context: Context) {
        view.text = text
        view.onClick = onClick
        view.onDoubleClick = onDoubleClick
        view.onDragStart = onDragStart
        view.onDragEnd = onDragEnd
    }
}

final class TitleHitView: NSView, NSDraggingSource {
    var text = ""
    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onDragStart: () -> Void = {}
    var onDragEnd: () -> Void = {}
    private var downAt: NSPoint?
    private var cancelMonitor: Any?
    private var dragCancelled = false
    private var pendingSingleClick: DispatchWorkItem?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var needsPanelToBecomeKey: Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event)
            return
        }
        if event.clickCount >= 2 {
            cancelPendingSingleClick()
        }
        downAt = event.locationInWindow
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = downAt else { return }
        let p = event.locationInWindow
        guard hypot(p.x - start.x, p.y - start.y) > 4 else { return }
        cancelPendingSingleClick()
        downAt = nil
        dragCancelled = false
        cancelMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { self?.dragCancelled = true }
            return event
        }
        onDragStart()
        let image = dragImage()
        let local = convert(p, from: nil)
        let item = NSDraggingItem(pasteboardWriter: text as NSString)
        item.setDraggingFrame(NSRect(x: local.x - 16, y: local.y - image.size.height / 2,
                                     width: image.size.width, height: image.size.height),
                              contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        guard downAt != nil else { return }
        downAt = nil
        if event.clickCount >= 2, let onDoubleClick {
            cancelPendingSingleClick()
            onDoubleClick()
            return
        }
        guard let onClick else { return }
        if onDoubleClick == nil {
            onClick()
            return
        }
        cancelPendingSingleClick()
        let work = DispatchWorkItem { [weak self] in
            self?.pendingSingleClick = nil
            onClick()
        }
        pendingSingleClick = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    private func cancelPendingSingleClick() {
        pendingSingleClick?.cancel()
        pendingSingleClick = nil
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .move, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        NativeDropArea.updateTarget(at: screenPoint, in: window)
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                         operation: NSDragOperation) {
        if !dragCancelled { NativeDropArea.drop(at: screenPoint, in: window) }
        if let cancelMonitor { NSEvent.removeMonitor(cancelMonitor) }
        cancelMonitor = nil
        NativeDropArea.updateTarget(at: nil, in: window)
        onDragEnd()
    }

    private func dragImage() -> NSImage {
        let title = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.white,
        ])
        let size = NSSize(width: min(title.size().width + 20, 360), height: title.size().height + 10)
        return NSImage(size: size, flipped: false) { r in
            NSColor(white: 0.14, alpha: 0.95).setFill()
            NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7).fill()
            title.draw(with: r.insetBy(dx: 10, dy: 5), options: [.truncatesLastVisibleLine, .usesLineFragmentOrigin])
            return true
        }
    }
}

// MARK: - 零干扰右键直达桥接（单本地监听器，不阻挡左键点击/悬停/滚动/tooltip）

struct RightClickAction: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> RightClickArea {
        let view = RightClickArea()
        view.onRightClick = action
        RightClickArea.register(view)
        return view
    }

    func updateNSView(_ view: RightClickArea, context: Context) {
        view.onRightClick = action
    }

    static func dismantleNSView(_ view: RightClickArea, coordinator: ()) {
        RightClickArea.unregister(view)
    }
}

final class RightClickArea: NSView {
    private static let areas = NSHashTable<RightClickArea>.weakObjects()
    private static var monitor: Any?

    var onRightClick: () -> Void = {}

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    static func register(_ view: RightClickArea) {
        areas.add(view)
        installMonitorIfNeeded()
    }

    static func unregister(_ view: RightClickArea) {
        areas.remove(view)
        if areas.allObjects.isEmpty, let existing = monitor {
            NSEvent.removeMonitor(existing)
            monitor = nil
        }
    }

    private static func installMonitorIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            let consumed = MainActor.assumeIsolated {
                let isRightClick = event.type == .rightMouseDown
                    || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
                guard isRightClick, let window = event.window else { return false }
                let pointInWindow = event.locationInWindow
                for area in areas.allObjects {
                    guard area.window === window, !area.isHiddenOrHasHiddenAncestor else { continue }
                    let local = area.convert(pointInWindow, from: nil)
                    if area.bounds.intersection(area.visibleRect).contains(local) {
                        area.onRightClick()
                        return true
                    }
                }
                return false
            }
            return consumed ? nil : event
        }
    }
}
