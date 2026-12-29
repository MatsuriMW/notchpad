import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Shared native AppKit editor powering all quick-capture bars and inline item editors.
/// Delegates soft breaks, pair wrapping, double-bracket `[[WikiLink]]` wrapping, and indent/outdent to `OutlineEditorEngine`.
struct OutlineCaptureEditor: NSViewRepresentable {
    let model: AppModel
    @Binding var text: String
    @Binding var measuredHeight: CGFloat
    let placeholder: String
    var mode: OutlineEditorMode = .outline
    var allowShiftReturnNewline = true
    var shiftReturnIndentsChild: Bool? = nil
    var showSubmitContextMenu = true
    var minHeight: CGFloat = OutlineCaptureEditor.defaultMinHeight
    var maxHeight: CGFloat = OutlineCaptureEditor.defaultMaxHeight
    var fontSize: CGFloat = 13
    var focusTick = 0
    var autoFocusOnAppear = false
    var consumeAutoFocus: (() -> Bool)? = nil
    var onFocusChange: ((Bool) -> Void)? = nil
    var primaryMenuTitle: String = L.s("提交", "Save")
    var secondaryMenuTitle: String? = nil
    var currentPriority: TaskPriority? = nil
    var showPriorityMenu = false
    var onSelectPriority: ((TaskPriority?) -> Void)? = nil
    var targetDay: CaptureTargetDay? = nil
    var targetDayMenuTitle: String = L.s("目标日记", "Target Diary")
    var onSelectTargetDay: ((CaptureTargetDay) -> Void)? = nil
    let onPrimarySubmit: () -> Void
    var onSecondarySubmit: (() -> Void)? = nil

    static let defaultMinHeight: CGFloat = 22
    static let defaultMaxHeight: CGFloat = 128

    // Keep existing call sites clean while supporting configurable heights.
    static var minHeight: CGFloat { defaultMinHeight }
    static var maxHeight: CGFloat { defaultMaxHeight }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay

        let textView = OutlineNSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: minHeight))
        textView.configureOutlineStyle(placeholder: placeholder, fontSize: fontSize)
        textView.delegate = context.coordinator
        textView.string = text
        textView.onFocusChanged = { [weak coordinator = context.coordinator] focused in
            coordinator?.handleFocusChanged(focused)
        }
        textView.onLayoutMetricsChanged = { [weak coordinator = context.coordinator] in
            coordinator?.updateHeightIfNeeded()
        }
        textView.onPrimarySubmit = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onPrimarySubmit()
        }
        textView.onSecondarySubmit = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSecondarySubmit?()
        }
        syncConfig(on: textView, coordinator: context.coordinator)

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.lastFocusTick = focusTick
        context.coordinator.updateHeightIfNeeded()

        if autoFocusOnAppear || consumeAutoFocus?() == true {
            context.coordinator.scheduleFocus(delay: .milliseconds(0), moveCaretToEnd: autoFocusOnAppear)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        syncConfig(on: textView, coordinator: context.coordinator)

        if textView.placeholderText != placeholder {
            textView.placeholderText = placeholder
            textView.needsDisplay = true
        }

        if !textView.hasMarkedText(), textView.string != text {
            context.coordinator.isApplyingExternalText = true
            textView.string = text
            if text.isEmpty {
                textView.undoManager?.removeAllActions()
                textView.setSelectedRange(NSRange(location: 0, length: 0))
            }
            context.coordinator.isApplyingExternalText = false
            textView.needsDisplay = true
            context.coordinator.updateHeightIfNeeded()
        }

        if focusTick != context.coordinator.lastFocusTick {
            context.coordinator.lastFocusTick = focusTick
            if focusTick > 0 {
                _ = consumeAutoFocus?()
                context.coordinator.scheduleFocus(delay: .milliseconds(10), moveCaretToEnd: false)
            }
        }
    }

    private func syncConfig(on textView: OutlineNSTextView, coordinator: Coordinator) {
        textView.mode = mode
        textView.allowShiftReturnNewline = allowShiftReturnNewline
        textView.shiftReturnIndentsChild = shiftReturnIndentsChild ?? (mode == .outline)
        textView.showSubmitContextMenu = showSubmitContextMenu
        textView.primaryMenuTitle = primaryMenuTitle
        textView.secondaryMenuTitle = secondaryMenuTitle
        textView.currentPriority = currentPriority
        textView.showPriorityMenu = showPriorityMenu
        textView.targetDay = targetDay
        textView.targetDayMenuTitle = targetDayMenuTitle
        textView.onSelectPriority = { [weak coordinator] p in
            coordinator?.parent.onSelectPriority?(p)
        }
        textView.onSelectTargetDay = { [weak coordinator] day in
            coordinator?.parent.onSelectTargetDay?(day)
        }
        if onSecondarySubmit != nil {
            textView.onSecondarySubmit = { [weak coordinator] in
                coordinator?.parent.onSecondarySubmit?()
            }
        } else {
            textView.onSecondarySubmit = nil
        }
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: OutlineCaptureEditor
        weak var textView: OutlineNSTextView?
        let fieldID = UUID()
        var lastFocusTick = 0
        var isApplyingExternalText = false
        private var focusTask: Task<Void, Never>?

        init(parent: OutlineCaptureEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalText, let textView else { return }
            let next = textView.string
            if parent.text != next {
                parent.text = next
            }
            textView.needsDisplay = true
            updateHeightIfNeeded()
        }

        func handleFocusChanged(_ focused: Bool) {
            parent.model.setFieldFocused(fieldID, focused)
            if focused {
                let cmdAction: () -> Void = { [weak self] in
                    guard let self else { return }
                    if self.parent.mode == .singleLineReturnSubmit, let secondary = self.parent.onSecondarySubmit {
                        secondary()
                    } else {
                        self.parent.onPrimarySubmit()
                    }
                }
                parent.model.registerCommandReturn(id: fieldID, action: cmdAction)
            } else {
                parent.model.registerCommandReturn(id: fieldID, action: nil)
            }
            parent.onFocusChange?(focused)
        }

        func scheduleFocus(delay: Duration, attempt: Int = 0, moveCaretToEnd: Bool) {
            focusTask?.cancel()
            focusTask = Task { @MainActor [weak self] in
                if delay > .zero {
                    try? await Task.sleep(for: delay)
                }
                guard !Task.isCancelled, let self, self.parent.model.expanded,
                      !self.parent.model.showingSettings,
                      let textView = self.textView
                else { return }
                if !self.parent.autoFocusOnAppear && self.parent.model.hasActiveInlineEdit {
                    return
                }
                guard let window = textView.window else {
                    if attempt < 1 {
                        self.scheduleFocus(delay: .milliseconds(60), attempt: attempt + 1, moveCaretToEnd: moveCaretToEnd)
                    }
                    return
                }
                self.parent.model.makeKey()
                window.makeFirstResponder(textView)
                if moveCaretToEnd {
                    let end = (textView.string as NSString).length
                    textView.setSelectedRange(NSRange(location: end, length: 0))
                }
            }
        }

        func updateHeightIfNeeded() {
            guard let textView,
                  let scrollView = textView.enclosingScrollView,
                  let layoutManager = textView.layoutManager,
                  let container = textView.textContainer
            else { return }
            let clipWidth = scrollView.contentView.bounds.width
            guard clipWidth >= 40 else { return }
            if abs(textView.frame.width - clipWidth) > 1 {
                textView.setFrameSize(NSSize(width: clipWidth, height: textView.frame.height))
            }
            if abs(container.containerSize.width - clipWidth) > 1 {
                container.containerSize = NSSize(width: clipWidth, height: .greatestFiniteMagnitude)
            }
            layoutManager.ensureLayout(for: container)
            let used = layoutManager.usedRect(for: container).height
            let inset = textView.textContainerInset.height * 2
            let rawDesired = ceil(used + inset)
            let desired = min(max(rawDesired, parent.minHeight), parent.maxHeight)
            if rawDesired <= parent.maxHeight + 1 {
                scrollView.contentView.scroll(to: .zero)
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
            guard abs(desired - parent.measuredHeight) > 0.5 else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if abs(desired - self.parent.measuredHeight) > 0.5 {
                    self.parent.measuredHeight = desired
                }
            }
        }

        func teardown() {
            focusTask?.cancel()
            focusTask = nil
            parent.model.setFieldFocused(fieldID, false)
            parent.model.unregisterCommandReturn(id: fieldID)
        }
    }
}
