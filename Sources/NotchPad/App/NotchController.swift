import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // 允许窗口贴着屏幕最顶端，盖住菜单栏 / allow the window to sit over the menu bar
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

struct NotchGeometry: Equatable {
    var screen: NSRect
    var notch: CGSize
    var headerHeight: CGFloat
    var hasPhysicalNotch: Bool
    var size: CGSize
    /// 窗口比黑色面板大一圈，留给阴影 / room around the panel for its shadow
    static let margin: CGFloat = 28

    /// 展开后黑色面板在屏幕上的位置
    var contentFrame: NSRect {
        NSRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height,
               width: size.width, height: size.height)
    }

    var panelFrame: NSRect {
        NSRect(x: contentFrame.minX - Self.margin, y: contentFrame.minY - Self.margin,
               width: size.width + Self.margin * 2, height: size.height + Self.margin)
    }

    /// 鼠标碰到这块就展开：刘海本身，左右各放宽一点，往上多 1pt 盖住屏幕最顶边
    /// Hovering here expands the panel: the notch, a bit wider, plus the very top edge
    var hotZone: NSRect {
        NSRect(x: screen.midX - notch.width / 2 - 8, y: screen.maxY - notch.height,
               width: notch.width + 16, height: notch.height + 1)
    }

    static func current(panel: PanelSpec? = nil) -> NotchGeometry {
        defaultHover(panel: panel)
    }

    static func defaultHover(panel: PanelSpec? = nil) -> NotchGeometry {
        let screens = NSScreen.screens
        let descriptors = descriptors(from: screens)
        let chosen = ScreenSelector.defaultHoverScreen(from: descriptors)
            .flatMap { d in screens.first { screenID($0) == d.id } }
            ?? NSScreen.main
            ?? screens[0]
        return from(chosen, panel: panel)
    }

    static func forHotKey(mouseLocation: NSPoint, panel: PanelSpec? = nil) -> NotchGeometry {
        let screens = NSScreen.screens
        let descriptors = descriptors(from: screens)
        let chosen = ScreenSelector.hotKeyScreen(
            from: descriptors,
            mouseX: Double(mouseLocation.x),
            mouseY: Double(mouseLocation.y)
        )
        .flatMap { d in screens.first { screenID($0) == d.id } }
        ?? NSScreen.main
        ?? screens[0]
        return from(chosen, panel: panel)
    }

    static func containing(center: NSPoint, panel: PanelSpec? = nil) -> NotchGeometry? {
        let screens = NSScreen.screens
        let descriptors = descriptors(from: screens)
        guard let matched = ScreenSelector.screenContaining(
            centerX: Double(center.x),
            centerY: Double(center.y),
            from: descriptors
        ),
              let screen = screens.first(where: { screenID($0) == matched.id })
        else { return nil }
        return from(screen, panel: panel)
    }

    static func from(_ screen: NSScreen, panel: PanelSpec? = nil) -> NotchGeometry {
        let descriptor = descriptor(from: screen)
        let metrics = ScreenSelector.notchMetrics(for: descriptor)
        let notch = CGSize(width: metrics.notchWidth, height: metrics.hotZoneHeight)
        let resolved = PanelSizePolicy.clampedSize(
            preset: panel?.size,
            customWidth: panel?.width,
            customHeight: panel?.height,
            notchWidth: metrics.notchWidth,
            screenWidth: Double(screen.frame.width),
            screenHeight: Double(screen.frame.height),
            windowMargin: Double(Self.margin)
        )
        let size = CGSize(width: resolved.width, height: resolved.height)
        return NotchGeometry(
            screen: screen.frame,
            notch: notch,
            headerHeight: CGFloat(metrics.headerHeight),
            hasPhysicalNotch: metrics.hasPhysicalNotch,
            size: size
        )
    }

    private static func descriptors(from screens: [NSScreen]) -> [DisplayDescriptor] {
        screens.map(descriptor(from:))
    }

    private static func descriptor(from screen: NSScreen) -> DisplayDescriptor {
        let frame = screen.frame
        let visible = screen.visibleFrame
        return DisplayDescriptor(
            id: screenID(screen),
            frame: DisplayRect(x: frame.origin.x, y: frame.origin.y, width: frame.width, height: frame.height),
            visibleFrame: DisplayRect(x: visible.origin.x, y: visible.origin.y, width: visible.width, height: visible.height),
            safeAreaTop: Double(screen.safeAreaInsets.top),
            auxTopLeftWidth: screen.auxiliaryTopLeftArea.map { Double($0.width) },
            auxTopRightWidth: screen.auxiliaryTopRightArea.map { Double($0.width) },
            isMain: screen === NSScreen.main
        )
    }

    private static func screenID(_ screen: NSScreen) -> String {
        if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return num.stringValue
        }
        let f = screen.frame
        return "\(Int(f.origin.x)),\(Int(f.origin.y)),\(Int(f.width))x\(Int(f.height))"
    }
}

@MainActor
private final class NotchViewport: ObservableObject {
    @Published var geometry: NotchGeometry

    init(geometry: NotchGeometry) {
        self.geometry = geometry
    }
}

private struct NotchHostedView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var viewport: NotchViewport

    var body: some View {
        let g = viewport.geometry
        NotchRootView(
            model: model,
            notch: g.notch,
            headerHeight: g.headerHeight,
            hasPhysicalNotch: g.hasPhysicalNotch,
            size: g.size,
            margin: NotchGeometry.margin
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// 管窗口和鼠标：碰到刘海展开，移开收起；支持全局热键在鼠标所在屏幕顶部居中唤醒
/// owns the window: hover the notch to expand, leave to collapse, or summon via global hotkey on the active display
@MainActor
final class NotchController {
    let model: AppModel
    let panel: NotchPanel
    private let viewport: NotchViewport
    private let globalHotKey = GlobalHotKey()
    private let focusCoordinator = FocusCoordinator()
    private var hoverGeometry: NotchGeometry
    private var geometry: NotchGeometry
    private var monitors: [Any] = []
    var expandTask: Task<Void, Never>?
    var collapseTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    private var resizeFrameTask: Task<Void, Never>?
    private var resizeGraceTask: Task<Void, Never>?
    private var inResizeGrace = false
    var retentionMode: NotchRetentionMode = .hover
    private var summonedByHotKey = false
    private var pendingRestoreFocus = false
    private var hoverCooldownUntil: Date = .distantPast
    private let debug = CommandLine.arguments.contains("--debug")

    init(model: AppModel) {
        self.model = model
        hoverGeometry = .defaultHover(panel: model.config.panel)
        geometry = hoverGeometry
        viewport = NotchViewport(geometry: geometry)
        panel = NotchPanel(contentRect: geometry.panelFrame,
                           styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true   // 点按钮不抢键盘，点输入框才接管
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: NotchHostedView(model: model, viewport: viewport))
        host.sizingOptions = []
        panel.contentView = host

        model.makeKey = { [weak self] in
            guard let self else { return }
            self.focusCoordinator.recordPreviousApp()
            self.panel.makeKey()
        }
        model.collapse = { [weak self] in self?.collapse(force: true, restoreFocus: false) }
        model.panelChanged = { [weak self] in self?.screensChanged(animateResize: true) }
        model.hotKeyChanged = { [weak self] in self?.syncGlobalHotKey() }
        model.hotKeyRecordingChanged = { [weak self] recording in self?.setHotKeyRecording(recording) }
        model.onQuickCaptureSubmitted = { [weak self] message, isError in
            guard let self else { return }
            if isError {
                CaptureToastHUD.shared.show(message, isError: true)
                return
            }
            guard self.summonedByHotKey else { return }
            self.collapse(force: true, restoreFocus: true)
            CaptureToastHUD.shared.show(message, isError: false)
        }
        globalHotKey.onTrigger = { [weak self] in self?.toggleFromHotKey() }
        syncGlobalHotKey()
        wireRecordingCallbacks()
        installMonitors()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged(animateResize: false) }
        }
    }

    func expand(pin: Bool = false, makeKey: Bool = false) {
        expandTask?.cancel(); expandTask = nil
        hideTask?.cancel(); hideTask = nil
        pendingRestoreFocus = false
        focusCoordinator.cancelPendingRestore()
        if pin { retentionMode = .pinned }
        if !pin && geometry != hoverGeometry {
            applyGeometry(hoverGeometry, display: false, animateResize: false)
        } else if panel.frame != geometry.panelFrame {
            resizeFrameTask?.cancel(); resizeFrameTask = nil
            panel.setFrame(geometry.panelFrame, display: false)
        }
        guard !model.expanded else {
            if makeKey {
                if summonedByHotKey {
                    focusCoordinator.activatePanelForHotKey(panel)
                } else {
                    panel.orderFrontRegardless()
                    panel.makeKey()
                }
            }
            return
        }
        panel.ignoresMouseEvents = false
        if makeKey && summonedByHotKey {
            focusCoordinator.activatePanelForHotKey(panel)
        } else {
            panel.orderFrontRegardless()
            if makeKey { panel.makeKey() }
        }
        log("expand")
        withAnimation(.spring(response: 0.17, dampingFraction: 0.88)) { model.expanded = true }
        model.didExpand()
    }

    func collapse(force: Bool = false, restoreFocus: Bool = false) {
        collapseTask?.cancel(); collapseTask = nil
        if force && !restoreFocus {
            pendingRestoreFocus = false
            focusCoordinator.discardPendingRestore()
        }
        if force { retentionMode = .hover }
        guard model.expanded, retentionMode == .hover else { return }
        pendingRestoreFocus = restoreFocus
        if !restoreFocus {
            focusCoordinator.discardPendingRestore()
        }
        resizeFrameTask?.cancel(); resizeFrameTask = nil
        resizeGraceTask?.cancel(); resizeGraceTask = nil
        inResizeGrace = false
        summonedByHotKey = false
        if force {
            hoverCooldownUntil = Date().addingTimeInterval(0.15)
        }
        model.pendingMissingFile = nil
        model.captureTargetDay = .today
        model.stopRecordingHotKey()
        model.endEdit(save: true)   // 收起前把正在改的标题存好 / save an in-progress edit before closing
        model.search.close()
        model.showingSettings = false
        model.clearPendingTodoFocus()
        model.clearFocus()
        model.clearDrag()
        model.didCollapse()
        panel.makeFirstResponder(nil)
        panel.ignoresMouseEvents = true
        log("collapse")
        withAnimation(.spring(response: 0.14, dampingFraction: 0.96)) { model.expanded = false }
        // 收完再把窗口撤掉：不占渲染，键盘焦点也按需回到原来的 app；若在副屏唤出则归位回悬停屏
        hideTask = later(.milliseconds(160)) { controller in
            controller.panel.orderOut(nil)
            if controller.geometry != controller.hoverGeometry {
                controller.applyGeometry(controller.hoverGeometry, display: false, animateResize: false)
            } else if controller.panel.frame != controller.geometry.panelFrame {
                controller.panel.setFrame(controller.geometry.panelFrame, display: false)
            }
            let shouldRestore = controller.pendingRestoreFocus
            controller.pendingRestoreFocus = false
            controller.focusCoordinator.restorePreviousAppAfterCollapse(shouldRestore: shouldRestore)
        }
    }

    // MARK: -

    func toggleFromHotKey() {
        expandTask?.cancel(); expandTask = nil
        collapseTask?.cancel(); collapseTask = nil
        hideTask?.cancel(); hideTask = nil

        let target = NotchGeometry.forHotKey(mouseLocation: NSEvent.mouseLocation, panel: model.config.panel)
        if model.expanded {
            if target.screen != geometry.screen {
                summonedByHotKey = true
                model.prepareForHotKeySummon()
                applyGeometry(target, display: true, animateResize: false)
                retentionMode = .pinned
                model.recordingCue.stop()
                focusCoordinator.activatePanelForHotKey(panel)
                log("move-hotkey")
                return
            }
            retentionMode = .hover
            model.recordingCue.stop()
            collapse(force: true, restoreFocus: true)
            return
        }

        summonedByHotKey = true
        if geometry != target {
            applyGeometry(target, display: false, animateResize: false)
        }
        model.prepareForHotKeySummon()
        expand(pin: true, makeKey: true)
    }

    private func syncGlobalHotKey() {
        switch model.config.resolvedHotKey {
        case .enabled(let shortcut):
            let ok = globalHotKey.apply(shortcut)
            model.hotKeyRegistrationFailed = !ok
        case .disabled, .invalid:
            _ = globalHotKey.apply(nil)
            model.hotKeyRegistrationFailed = false
        }
    }

    private func setHotKeyRecording(_ recording: Bool) {
        let ok = globalHotKey.setSuspended(recording)
        if !recording {
            if case .enabled = model.config.resolvedHotKey {
                model.hotKeyRegistrationFailed = !ok
            } else {
                model.hotKeyRegistrationFailed = false
            }
        }
    }

    private func applyGeometry(_ next: NotchGeometry, display: Bool, animateResize: Bool) {
        let previous = geometry
        geometry = next
        resizeFrameTask?.cancel()
        resizeFrameTask = nil
        resizeGraceTask?.cancel()
        resizeGraceTask = nil
        inResizeGrace = false

        if animateResize && model.expanded && previous.screen == next.screen {
            let prevFrame = previous.panelFrame
            let nextFrame = next.panelFrame
            let maxWidth = max(panel.frame.width, prevFrame.width, nextFrame.width)
            let maxHeight = max(panel.frame.height, prevFrame.height, nextFrame.height)
            let animationFrame = NSRect(
                x: next.screen.midX - maxWidth / 2,
                y: next.screen.maxY - maxHeight,
                width: maxWidth,
                height: maxHeight
            )
            if panel.frame != animationFrame {
                panel.setFrame(animationFrame, display: false)
            }
            collapseTask?.cancel()
            collapseTask = nil
            inResizeGrace = true
            resizeGraceTask = later(.milliseconds(380)) { controller in
                controller.inResizeGrace = false
                controller.resizeGraceTask = nil
                controller.mouseMoved()
            }
            withAnimation(.spring(response: 0.18, dampingFraction: 0.88)) {
                viewport.geometry = next
            }
            if panel.frame != nextFrame {
                resizeFrameTask = later(.milliseconds(320)) { controller in
                    controller.resizeFrameTask = nil
                    guard controller.panel.frame != controller.geometry.panelFrame else { return }
                    controller.panel.setFrame(controller.geometry.panelFrame, display: false)
                }
            }
            return
        }

        viewport.geometry = next
        panel.setFrame(next.panelFrame, display: display)
    }

    private func installMonitors() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        add(NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        })
        add(NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] event in
            MainActor.assumeIsolated { self?.mouseMoved() }
            return event
        })
        // 点了别的 app → 收起（不抢回焦点）
        add(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.model.pickingFile, self.retentionMode != .cueLocked else { return }
                self.pendingRestoreFocus = false
                self.focusCoordinator.discardPendingRestore()
                self.collapse(force: true, restoreFocus: false)
            }
        })
        add(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.handleKey(event) ?? false }
            return consumed ? nil : event
        })
    }

    private func add(_ monitor: Any?) {
        if let monitor { monitors.append(monitor) }
    }

    private func mouseMoved() {
        let p = NSEvent.mouseLocation
        if model.expanded {
            let keepRect = geometry.contentFrame.insetBy(dx: -12, dy: -12)
            let bridgeRect = geometry.hotZone.union(geometry.contentFrame.insetBy(dx: -8, dy: 0))
            let inside = keepRect.contains(p) || geometry.hotZone.contains(p) || bridgeRect.contains(p)
            if inside || model.isInteractionActive || retentionMode != .hover || inResizeGrace {
                collapseTask?.cancel(); collapseTask = nil
            } else if collapseTask == nil {
                collapseTask = later(.milliseconds(220)) { $0.collapse(force: false, restoreFocus: false) }
            }
        } else if hoverGeometry.hotZone.contains(p) && !model.recordingCue.shieldEnabled && Date() >= hoverCooldownUntil {
            if expandTask == nil { expandTask = later(.milliseconds(45)) { $0.expand() } }
        } else {
            expandTask?.cancel(); expandTask = nil
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard model.expanded else { return false }
        if model.recordingHotKey {
            let code = UInt32(event.keyCode)
            if HotKeyShortcut.isModifierKeyCode(code) { return true }
            let mods = shortcutModifiers(from: event.modifierFlags)
            if event.keyCode == 53 && !mods.contains(.command) && !mods.contains(.option) && !mods.contains(.control) {
                model.stopRecordingHotKey()
                return true
            }
            let shortcut = HotKeyShortcut(keyCode: code, modifiers: mods)
            if let error = shortcut.validationError {
                switch error {
                case .escapeForbidden:
                    model.hotKeyNotice = L.s("Esc 不可作为全局快捷键", "Esc cannot be used as a global shortcut")
                case .unsupportedKey:
                    model.hotKeyNotice = L.s("不支持该按键，请改用字母、数字、常用符号或 F1–F20", "Unsupported key; use letters, digits, common symbols, or F1–F20")
                case .missingModifier, .modifierOnly:
                    model.hotKeyNotice = L.s("请至少搭配 ⌘ / ⌥ / ⌃，或直接使用 F1–F20", "Include ⌘, ⌥, or ⌃ (or use F1–F20)")
                }
            } else {
                model.applyRecordedHotKey(shortcut)
            }
            return true
        }
        if handleCueKey(event) { return true }
        if event.keyCode == 53 { // Esc
            // 输入法还在选字时，Esc 留给输入法 / let the input method use Esc while composing
            if let tv = panel.firstResponder as? NSTextView, tv.hasMarkedText() { return false }
            if model.pendingMissingFile != nil {
                model.cancelMissingFilePrompt()
                return true
            }
            // 正在改某一条的标题：Esc 只取消这次修改 / while editing a title, Esc only cancels the edit
            if model.hasActiveInlineEdit {
                model.endEdit(save: false)
                return true
            }
            if model.search.isPresented {
                model.closeGlobalSearch()
                return true
            }
            if model.showingSettings {
                model.showingSettings = false
                return true
            }
            collapse(force: true, restoreFocus: true)
            return true
        }
        // Return confirms missing-file prompt when open; ⌘ + Return handles secondary submit.
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if (event.keyCode == 36 || event.keyCode == 76) && mods.isEmpty && model.pendingMissingFile != nil {
            if let tv = panel.firstResponder as? NSTextView, tv.hasMarkedText() { return false }
            model.confirmCreateMissingFile()
            return true
        }
        if (event.keyCode == 36 || event.keyCode == 76) && mods == .command {
            if let tv = panel.firstResponder as? NSTextView, tv.hasMarkedText() { return false }
            if let handler = model.commandReturnHandler {
                handler.action()
                return true
            }
        }
        // ⌘F：打开并聚焦全局统一搜索框 / ⌘F open and focus global search
        if mods == .command && (event.keyCode == 3 || event.charactersIgnoringModifiers?.lowercased() == "f") {
            if let tv = panel.firstResponder as? NSTextView, tv.hasMarkedText() { return false }
            model.openGlobalSearch()
            return true
        }
        // ⌃Tab / ⌃⇧Tab：顺序循环切换 tab / cycle tabs
        if event.keyCode == 48 && (mods == .control || mods == [.control, .shift]),
           !model.showingSettings, model.visibleTabs.count > 1 {
            if let tv = panel.firstResponder as? NSTextView, tv.hasMarkedText() { return false }
            let delta = mods.contains(.shift) ? -1 : 1
            model.selectTab(TabBarScrollPolicy.nextTabIndex(current: model.tabIndex, count: model.visibleTabs.count, delta: delta))
            return true
        }
        // ⌘1、⌘2… 切换 tab / ⌘1, ⌘2… switch tabs
        if event.modifierFlags.contains(.command),
           let c = event.charactersIgnoringModifiers, let n = Int(c), (1...min(9, model.visibleTabs.count)).contains(n) {
            model.selectTab(n - 1)
            return true
        }
        return false
    }

    private func log(_ message: String) {
        guard debug else { return }
        print("\(Date().formatted(.dateTime.hour().minute().second())) \(message)  notch=\(geometry.notch) hot=\(geometry.hotZone)")
        fflush(stdout)
    }

    private func shortcutModifiers(from flags: NSEvent.ModifierFlags) -> HotKeyShortcut.Modifiers {
        var mods: HotKeyShortcut.Modifiers = []
        if flags.contains(.control) { mods.insert(.control) }
        if flags.contains(.option) { mods.insert(.option) }
        if flags.contains(.shift) { mods.insert(.shift) }
        if flags.contains(.command) { mods.insert(.command) }
        return mods
    }

    private func screensChanged(animateResize: Bool = false) {
        hoverGeometry = NotchGeometry.defaultHover(panel: model.config.panel)
        if model.expanded {
            let center = NSPoint(x: geometry.screen.midX, y: geometry.screen.midY)
            let next = NotchGeometry.containing(center: center, panel: model.config.panel) ?? hoverGeometry
            guard next != geometry else { return }
            applyGeometry(next, display: true, animateResize: animateResize)
        } else {
            guard hoverGeometry != geometry else { return }
            applyGeometry(hoverGeometry, display: false, animateResize: false)
        }
    }

    private func later(_ delay: Duration, _ action: @escaping (NotchController) -> Void) -> Task<Void, Never> {
        Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            action(self)
        }
    }
}
