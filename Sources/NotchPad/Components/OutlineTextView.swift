import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Native AppKit multi-line outline editor powering QuickCaptureBar in outline mode.
/// Delegates soft breaks, pair wrapping, double-bracket WikiLinks, and indent/outdent to `OutlineEditorEngine`.
struct OutlineCaptureEditor: NSViewRepresentable {
    let model: AppModel
    @Binding var text: String
    @Binding var measuredHeight: CGFloat
    let placeholder: String
    let focusTick: Int
    var consumeAutoFocus: (() -> Bool)? = nil
    let onPrimarySubmit: () -> Void
    let onSecondarySubmit: (() -> Void)?

    static let minHeight: CGFloat = 22
    static let maxHeight: CGFloat = 128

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

        let textView = OutlineNSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: Self.minHeight))
        textView.configureOutlineStyle(placeholder: placeholder)
        textView.delegate = context.coordinator
        textView.string = text
        textView.onFocusChanged = { [weak coordinator = context.coordinator] focused in
            coordinator?.handleFocusChanged(focused)
        }
        textView.onPrimarySubmit = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onPrimarySubmit()
        }
        textView.onSecondarySubmit = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSecondarySubmit?()
        }

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.lastFocusTick = focusTick
        context.coordinator.updateHeightIfNeeded()

        if consumeAutoFocus?() == true {
            context.coordinator.scheduleFocus(delay: .milliseconds(0))
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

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
                context.coordinator.scheduleFocus(delay: .milliseconds(10))
            }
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
            parent.model.registerCommandReturn(
                id: fieldID,
                action: focused ? { [weak self] in self?.parent.onPrimarySubmit() } : nil
            )
        }

        func scheduleFocus(delay: Duration) {
            focusTask?.cancel()
            focusTask = Task { @MainActor [weak self] in
                if delay > .zero {
                    try? await Task.sleep(for: delay)
                }
                guard !Task.isCancelled, let self, self.parent.model.expanded,
                      !self.parent.model.showingSettings, !self.parent.model.hasActiveInlineEdit,
                      let textView = self.textView
                else { return }
                self.parent.model.makeKey()
                textView.window?.makeFirstResponder(textView)
            }
        }

        func updateHeightIfNeeded() {
            guard let textView, let layoutManager = textView.layoutManager, let container = textView.textContainer else { return }
            layoutManager.ensureLayout(for: container)
            let used = layoutManager.usedRect(for: container).height
            let inset = textView.textContainerInset.height * 2
            let desired = min(max(ceil(used + inset), OutlineCaptureEditor.minHeight), OutlineCaptureEditor.maxHeight)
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

final class OutlineNSTextView: NSTextView {
    var placeholderText = ""
    var onFocusChanged: ((Bool) -> Void)?
    var onPrimarySubmit: (() -> Void)?
    var onSecondarySubmit: (() -> Void)?

    func configureOutlineStyle(placeholder: String) {
        self.placeholderText = placeholder
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        paragraph.defaultTabInterval = 24
        let font = NSFont.systemFont(ofSize: 13)
        let textColor = NSColor.white.withAlphaComponent(0.92)
        self.font = font
        self.textColor = textColor
        insertionPointColor = textColor
        defaultParagraphStyle = paragraph
        typingAttributes = [
            .font: font,
            .foregroundColor: textColor,
            .paragraphStyle: paragraph,
        ]
        drawsBackground = false
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        isAutomaticLinkDetectionEnabled = false
        textContainerInset = NSSize(width: 0, height: 2)
        textContainer?.lineFragmentPadding = 1
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        textContainer?.widthTracksTextView = true
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocusChanged?(true) }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { onFocusChanged?(false) }
        return ok
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !hasMarkedText(), !placeholderText.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font ?? NSFont.systemFont(ofSize: 13),
            .foregroundColor: NSColor.white.withAlphaComponent(0.30),
        ]
        let origin = NSPoint(
            x: textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0),
            y: textContainerInset.height
        )
        (placeholderText as NSString).draw(at: origin, withAttributes: attrs)
    }

    override func keyDown(with event: NSEvent) {
        if hasMarkedText() {
            super.keyDown(with: event)
            return
        }
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
        switch event.keyCode {
        case 36, 76: // Return / Keypad Enter
            if mods.contains(.command) && mods.contains(.shift) {
                onSecondarySubmit?()
                return
            }
            if mods.contains(.command) || mods.contains(.control) {
                onPrimarySubmit?()
                return
            }
            if mods.contains(.shift) {
                insertText(OutlineEditorEngine.softBreakToken, replacementRange: selectedRange())
                return
            }
            if let edit = OutlineEditorEngine.outlineReturnEdit(in: string, selection: selectedRange()) {
                applyEdit(edit)
                return
            }
            super.keyDown(with: event)

        case 48: // Tab / Shift+Tab
            if !mods.contains(.command) && !mods.contains(.control) && !mods.contains(.option) {
                let outdent = mods.contains(.shift)
                if let edit = OutlineEditorEngine.indentLinesEdit(in: string, selection: selectedRange(), outdent: outdent) {
                    applyEdit(edit)
                }
                return
            }
            super.keyDown(with: event)

        case 51: // Backspace — atomically remove soft break token
            if mods.isEmpty, let edit = OutlineEditorEngine.softBreakDeleteEdit(in: string, selection: selectedRange()) {
                applyEdit(edit)
                return
            }
            super.keyDown(with: event)

        default:
            super.keyDown(with: event)
        }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let text: String
        if let s = string as? String {
            text = s
        } else if let a = string as? NSAttributedString {
            text = a.string
        } else {
            super.insertText(string, replacementRange: replacementRange)
            return
        }

        if !hasMarkedText() {
            let sel = replacementRange.location != NSNotFound ? replacementRange : selectedRange()
            if let edit = OutlineEditorEngine.pairWrapEdit(in: self.string, selection: sel, insertedChar: text) {
                applyEdit(edit)
                return
            }
        }
        super.insertText(string, replacementRange: replacementRange)
    }

    private func applyEdit(_ edit: TextSelectionEdit) {
        breakUndoCoalescing()
        guard shouldChangeText(in: edit.replaceRange, replacementString: edit.replacement) else { return }
        textStorage?.replaceCharacters(in: edit.replaceRange, with: edit.replacement)
        didChangeText()
        setSelectedRange(edit.newSelection)
        scrollRangeToVisible(edit.newSelection)
    }
}
