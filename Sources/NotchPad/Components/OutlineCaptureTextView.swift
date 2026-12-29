import AppKit
#if canImport(NotchPadCore)
import NotchPadCore
#endif

enum OutlineEditorMode: Equatable {
    /// Multi-line outline editor: Return inserts newline/indent, ⌘Return submits.
    case outline
    /// Compact editor: Return submits, ⇧Return optionally inserts newline, [[ and pair wrapping stay active.
    case singleLineReturnSubmit
}

final class OutlineNSTextView: NSTextView {
    var mode: OutlineEditorMode = .outline
    var allowShiftReturnNewline = true
    var shiftReturnIndentsChild = true
    var showSubmitContextMenu = true
    var placeholderText = ""
    var primaryMenuTitle = L.s("提交", "Save")
    var secondaryMenuTitle: String?
    var currentPriority: TaskPriority?
    var showPriorityMenu = false
    var targetDay: CaptureTargetDay?
    var targetDayMenuTitle = L.s("目标日记", "Target Diary")
    var onFocusChanged: ((Bool) -> Void)?
    var onLayoutMetricsChanged: (() -> Void)?
    var onPrimarySubmit: (() -> Void)?
    var onSecondarySubmit: (() -> Void)?
    var onSelectPriority: ((TaskPriority?) -> Void)?
    var onSelectTargetDay: ((CaptureTargetDay) -> Void)?
    private var lastReportedWidth: CGFloat = 0

    func configureOutlineStyle(placeholder: String, fontSize: CGFloat = 13) {
        self.placeholderText = placeholder
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        paragraph.defaultTabInterval = 24
        let font = NSFont.systemFont(ofSize: fontSize)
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

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            lastReportedWidth = bounds.width
            onLayoutMetricsChanged?()
        }
    }

    override func layout() {
        super.layout()
        if abs(bounds.width - lastReportedWidth) > 1 {
            lastReportedWidth = bounds.width
            onLayoutMetricsChanged?()
        }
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
            if mode == .singleLineReturnSubmit {
                if mods.contains(.command) || mods.contains(.control) {
                    if let onSecondarySubmit {
                        onSecondarySubmit()
                    } else {
                        onPrimarySubmit?()
                    }
                    return
                }
                if mods.contains(.shift), allowShiftReturnNewline {
                    if let edit = OutlineEditorEngine.shiftReturnBulletEdit(
                        in: string,
                        selection: selectedRange(),
                        indentChildFromTopLevel: shiftReturnIndentsChild
                    ) {
                        applyEdit(edit)
                    } else {
                        super.insertNewline(nil)
                    }
                    return
                }
                onPrimarySubmit?()
                return
            }
            if mods.contains(.command) || mods.contains(.control) {
                onPrimarySubmit?()
                return
            }
            if mods.contains(.shift) {
                if let edit = OutlineEditorEngine.shiftReturnBulletEdit(
                    in: string,
                    selection: selectedRange(),
                    indentChildFromTopLevel: shiftReturnIndentsChild
                ) {
                    applyEdit(edit)
                    return
                }
                super.keyDown(with: event)
                return
            }
            if let edit = OutlineEditorEngine.outlineReturnEdit(in: string, selection: selectedRange()) {
                applyEdit(edit)
                return
            }
            super.keyDown(with: event)

        case 48: // Tab / Shift+Tab
            let canIndentBullet = mode == .outline
                || (allowShiftReturnNewline && OutlineEditorEngine.isUnorderedBulletLine(in: string, at: selectedRange().location))
            if canIndentBullet && !mods.contains(.command) && !mods.contains(.control) && !mods.contains(.option) {
                let outdent = mods.contains(.shift)
                if let edit = OutlineEditorEngine.indentLinesEdit(in: string, selection: selectedRange(), outdent: outdent) {
                    applyEdit(edit)
                }
                return
            }
            super.keyDown(with: event)

        case 51: // Backspace — atomically remove soft break tokens or outdent/remove bullet markers
            let canHandleBulletDelete = mode == .outline || allowShiftReturnNewline
            if canHandleBulletDelete, mods.isEmpty,
               let edit = OutlineEditorEngine.bulletBackspaceEdit(in: string, selection: selectedRange()) {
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

    override func paste(_ sender: Any?) {
        let supportsOutlinePaste = mode == .outline || allowShiftReturnNewline
        guard supportsOutlinePaste, !hasMarkedText() else {
            super.paste(sender)
            return
        }

        let pb = NSPasteboard.general
        let plain = pb.string(forType: .string)
        let html = pb.string(forType: .html)
        let rtfData = pb.data(forType: .rtf)
        let ctx = OutlinePasteNormalizer.caretContext(in: string, selection: selectedRange())

        let normalized: String? = {
            if let plain, OutlinePasteNormalizer.hasExplicitMultiLevelIndent(plain),
               let result = OutlinePasteNormalizer.normalizePlainTextList(
                   plain,
                   baseIndent: ctx.baseIndent,
                   stripFirstLinePrefix: ctx.stripFirstLinePrefix
               ) {
                return result
            }
            if let html,
               let result = OutlinePasteNormalizer.normalizeHTMLList(
                   html,
                   baseIndent: ctx.baseIndent,
                   stripFirstLinePrefix: ctx.stripFirstLinePrefix
               ) {
                return result
            }
            if let rtfData,
               let paragraphs = Self.extractRTFListParagraphs(from: rtfData),
               let result = OutlinePasteNormalizer.normalizeRichParagraphs(
                   paragraphs,
                   baseIndent: ctx.baseIndent,
                   stripFirstLinePrefix: ctx.stripFirstLinePrefix
               ) {
                return result
            }
            if let plain,
               let result = OutlinePasteNormalizer.normalizePlainTextList(
                   plain,
                   baseIndent: ctx.baseIndent,
                   stripFirstLinePrefix: ctx.stripFirstLinePrefix
               ) {
                return result
            }
            return nil
        }()

        guard let normalized else {
            super.paste(sender)
            return
        }

        let end = ctx.replaceRange.location + (normalized as NSString).length
        applyEdit(TextSelectionEdit(
            replaceRange: ctx.replaceRange,
            replacement: normalized,
            newSelection: NSRange(location: end, length: 0)
        ))
    }

    private static func extractRTFListParagraphs(from data: Data) -> [PasteRichParagraph]? {
        guard let attr = try? NSAttributedString(
            data: data,
            options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil
        ) else { return nil }
        let full = attr.string as NSString
        guard full.length > 0 else { return nil }

        var rawEntries: [(indent: Int, listDepth: Int?, ordered: Bool, ordinal: Int?, text: String)] = []
        var location = 0
        var hasListObject = false

        while location < full.length {
            let paraRange = full.paragraphRange(for: NSRange(location: location, length: 0))
            location = paraRange.location + paraRange.length
            let rawText = full.substring(with: paraRange)
                .trimmingCharacters(in: CharacterSet.newlines)
            guard !rawText.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let style = attr.attribute(.paragraphStyle, at: paraRange.location, effectiveRange: nil) as? NSParagraphStyle
            let lists = style?.textLists ?? []
            if !lists.isEmpty {
                hasListObject = true
                let list = lists.last!
                let fmt = list.markerFormat
                let isOrdered = fmt != .disc && fmt != .circle && fmt != .square && fmt != .hyphen && fmt != .box && fmt != .check && fmt != .diamond
                let trimmed = rawText.trimmingCharacters(in: .whitespaces)
                let cleaned: String
                if let m = OutlinePasteNormalizer.matchLeadingMarker(in: trimmed) {
                    cleaned = String(trimmed.dropFirst(m.consumedLength))
                } else {
                    cleaned = trimmed
                }
                rawEntries.append((
                    indent: Int((style?.headIndent ?? 0).rounded()),
                    listDepth: max(0, lists.count - 1),
                    ordered: isOrdered,
                    ordinal: nil,
                    text: cleaned
                ))
            } else {
                let indent = Int((style?.headIndent ?? 0).rounded())
                let trimmed = rawText.trimmingCharacters(in: .whitespaces)
                if let m = OutlinePasteNormalizer.matchLeadingMarker(in: trimmed) {
                    rawEntries.append((
                        indent: indent,
                        listDepth: nil,
                        ordered: m.isOrdered,
                        ordinal: m.ordinal,
                        text: String(trimmed.dropFirst(m.consumedLength))
                    ))
                } else {
                    rawEntries.append((indent: indent, listDepth: nil, ordered: false, ordinal: nil, text: trimmed))
                }
            }
        }

        guard hasListObject || Set(rawEntries.map(\.indent)).count >= 2 else { return nil }
        let depths = hasListObject && rawEntries.allSatisfy({ $0.listDepth != nil })
            ? rawEntries.compactMap(\.listDepth)
            : OutlinePasteNormalizer.computeDepths(indents: rawEntries.map(\.indent))
        return zip(rawEntries, depths).map { entry, depth in
            PasteRichParagraph(depth: depth, ordered: entry.ordered, ordinal: entry.ordinal, text: entry.text)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let baseMenu = super.menu(for: event) ?? NSMenu()
        guard showSubmitContextMenu else { return baseMenu }
        let hasText = OutlineMarkdownFormatter.hasMeaningfulContent(string)

        let custom = NSMenu()
        custom.autoenablesItems = false

        let primaryItem = NSMenuItem(title: primaryMenuTitle, action: #selector(handleMenuPrimarySubmit), keyEquivalent: "")
        primaryItem.target = self
        primaryItem.isEnabled = hasText
        custom.addItem(primaryItem)

        if let secondaryMenuTitle, onSecondarySubmit != nil {
            let secondaryItem = NSMenuItem(title: secondaryMenuTitle, action: #selector(handleMenuSecondarySubmit), keyEquivalent: "")
            secondaryItem.target = self
            secondaryItem.isEnabled = hasText
            custom.addItem(secondaryItem)
        }

        if showPriorityMenu || targetDay != nil {
            custom.addItem(.separator())
        }

        if showPriorityMenu {
            let prioMenu = NSMenu(title: L.s("优先级", "Priority"))
            prioMenu.autoenablesItems = false
            for p in TaskPriority.allCases {
                let item = NSMenuItem(title: p.label, action: #selector(handleMenuPriority(_:)), keyEquivalent: "")
                item.target = self
                item.tag = p.rawValue
                item.state = currentPriority == p ? .on : .off
                prioMenu.addItem(item)
            }
            prioMenu.addItem(.separator())
            let noneItem = NSMenuItem(title: L.s("无优先级", "None"), action: #selector(handleMenuPriority(_:)), keyEquivalent: "")
            noneItem.target = self
            noneItem.tag = 0
            noneItem.state = currentPriority == nil ? .on : .off
            prioMenu.addItem(noneItem)

            let prioRoot = NSMenuItem(title: L.s("优先级", "Priority"), action: nil, keyEquivalent: "")
            prioRoot.submenu = prioMenu
            custom.addItem(prioRoot)
        }

        if let targetDay {
            let dayMenu = NSMenu(title: targetDayMenuTitle)
            dayMenu.autoenablesItems = false
            let todayItem = NSMenuItem(title: L.s("今天", "Today"), action: #selector(handleMenuTargetDay(_:)), keyEquivalent: "")
            todayItem.target = self
            todayItem.tag = CaptureTargetDay.today.rawValue
            todayItem.state = targetDay == .today ? .on : .off
            dayMenu.addItem(todayItem)

            let tomorrowItem = NSMenuItem(title: L.s("明天", "Tomorrow"), action: #selector(handleMenuTargetDay(_:)), keyEquivalent: "")
            tomorrowItem.target = self
            tomorrowItem.tag = CaptureTargetDay.tomorrow.rawValue
            tomorrowItem.state = targetDay == .tomorrow ? .on : .off
            dayMenu.addItem(tomorrowItem)

            let dayRoot = NSMenuItem(title: targetDayMenuTitle, action: nil, keyEquivalent: "")
            dayRoot.submenu = dayMenu
            custom.addItem(dayRoot)
        }

        custom.addItem(.separator())
        for item in baseMenu.items {
            baseMenu.removeItem(item)
            custom.addItem(item)
        }
        return custom
    }

    @objc private func handleMenuPrimarySubmit() {
        onPrimarySubmit?()
    }

    @objc private func handleMenuSecondarySubmit() {
        onSecondarySubmit?()
    }

    @objc private func handleMenuPriority(_ sender: NSMenuItem) {
        onSelectPriority?(TaskPriority(rawValue: sender.tag))
    }

    @objc private func handleMenuTargetDay(_ sender: NSMenuItem) {
        guard let day = CaptureTargetDay(rawValue: sender.tag) else { return }
        onSelectTargetDay?(day)
    }

    private func applyEdit(_ edit: TextSelectionEdit) {
        breakUndoCoalescing()
        guard shouldChangeText(in: edit.replaceRange, replacementString: edit.replacement) else { return }
        textStorage?.replaceCharacters(
            in: edit.replaceRange,
            with: NSAttributedString(string: edit.replacement, attributes: typingAttributes)
        )
        didChangeText()
        setSelectedRange(edit.newSelection)
        scrollRangeToVisible(edit.newSelection)
    }
}
