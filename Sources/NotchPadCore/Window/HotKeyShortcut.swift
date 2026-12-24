import Foundation

/// Pure-Foundation model for parsing, validating, and formatting global keyboard shortcuts.
/// Virtual key codes follow US ANSI layout (matching Carbon/AppKit `NSEvent.keyCode`).
public struct HotKeyShortcut: Equatable, Hashable, Sendable {
    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    public enum ConfigResolution: Equatable, Sendable {
        case enabled(HotKeyShortcut)
        case disabled
        case invalid(String)
    }

    public let keyCode: UInt32
    public let modifiers: Modifiers

    public init(keyCode: UInt32, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Default wake/collapse toggle shortcut: `⌥⇧N` (keyCode 45 = N).
    public static let defaultToggle = HotKeyShortcut(keyCode: 45, modifiers: [.option, .shift])

    private static let modifierKeyCodes: ClosedRange<UInt32> = 54...63
    private static let escapeKeyCode: UInt32 = 53

    private static let functionKeyCodes: Set<UInt32> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109,
        103, 111, 105, 107, 113, 106, 64, 79, 80, 90
    ]

    private struct KeyEntry {
        let code: UInt32
        let configName: String
        let displayName: String
        let aliases: [String]
    }

    private static let keyEntries: [KeyEntry] = [
        // Letters
        KeyEntry(code: 0, configName: "a", displayName: "A", aliases: []),
        KeyEntry(code: 11, configName: "b", displayName: "B", aliases: []),
        KeyEntry(code: 8, configName: "c", displayName: "C", aliases: []),
        KeyEntry(code: 2, configName: "d", displayName: "D", aliases: []),
        KeyEntry(code: 14, configName: "e", displayName: "E", aliases: []),
        KeyEntry(code: 3, configName: "f", displayName: "F", aliases: []),
        KeyEntry(code: 5, configName: "g", displayName: "G", aliases: []),
        KeyEntry(code: 4, configName: "h", displayName: "H", aliases: []),
        KeyEntry(code: 34, configName: "i", displayName: "I", aliases: []),
        KeyEntry(code: 38, configName: "j", displayName: "J", aliases: []),
        KeyEntry(code: 40, configName: "k", displayName: "K", aliases: []),
        KeyEntry(code: 37, configName: "l", displayName: "L", aliases: []),
        KeyEntry(code: 46, configName: "m", displayName: "M", aliases: []),
        KeyEntry(code: 45, configName: "n", displayName: "N", aliases: []),
        KeyEntry(code: 31, configName: "o", displayName: "O", aliases: []),
        KeyEntry(code: 35, configName: "p", displayName: "P", aliases: []),
        KeyEntry(code: 12, configName: "q", displayName: "Q", aliases: []),
        KeyEntry(code: 15, configName: "r", displayName: "R", aliases: []),
        KeyEntry(code: 1, configName: "s", displayName: "S", aliases: []),
        KeyEntry(code: 17, configName: "t", displayName: "T", aliases: []),
        KeyEntry(code: 32, configName: "u", displayName: "U", aliases: []),
        KeyEntry(code: 9, configName: "v", displayName: "V", aliases: []),
        KeyEntry(code: 13, configName: "w", displayName: "W", aliases: []),
        KeyEntry(code: 7, configName: "x", displayName: "X", aliases: []),
        KeyEntry(code: 16, configName: "y", displayName: "Y", aliases: []),
        KeyEntry(code: 6, configName: "z", displayName: "Z", aliases: []),

        // Digits
        KeyEntry(code: 29, configName: "0", displayName: "0", aliases: []),
        KeyEntry(code: 18, configName: "1", displayName: "1", aliases: []),
        KeyEntry(code: 19, configName: "2", displayName: "2", aliases: []),
        KeyEntry(code: 20, configName: "3", displayName: "3", aliases: []),
        KeyEntry(code: 21, configName: "4", displayName: "4", aliases: []),
        KeyEntry(code: 23, configName: "5", displayName: "5", aliases: []),
        KeyEntry(code: 22, configName: "6", displayName: "6", aliases: []),
        KeyEntry(code: 26, configName: "7", displayName: "7", aliases: []),
        KeyEntry(code: 28, configName: "8", displayName: "8", aliases: []),
        KeyEntry(code: 25, configName: "9", displayName: "9", aliases: []),

        // Punctuation
        KeyEntry(code: 24, configName: "=", displayName: "=", aliases: ["equal", "equals"]),
        KeyEntry(code: 27, configName: "-", displayName: "-", aliases: ["minus"]),
        KeyEntry(code: 30, configName: "]", displayName: "]", aliases: ["rightbracket"]),
        KeyEntry(code: 33, configName: "[", displayName: "[", aliases: ["leftbracket"]),
        KeyEntry(code: 39, configName: "'", displayName: "'", aliases: ["quote", "apostrophe"]),
        KeyEntry(code: 41, configName: ";", displayName: ";", aliases: ["semicolon"]),
        KeyEntry(code: 42, configName: "\\", displayName: "\\", aliases: ["backslash"]),
        KeyEntry(code: 43, configName: ",", displayName: ",", aliases: ["comma"]),
        KeyEntry(code: 44, configName: "/", displayName: "/", aliases: ["slash"]),
        KeyEntry(code: 47, configName: ".", displayName: ".", aliases: ["period", "dot"]),
        KeyEntry(code: 50, configName: "`", displayName: "`", aliases: ["grave", "backtick"]),

        // Special keys
        KeyEntry(code: 36, configName: "return", displayName: "↩", aliases: ["enter", "↩", "⏎"]),
        KeyEntry(code: 48, configName: "tab", displayName: "⇥", aliases: ["⇥"]),
        KeyEntry(code: 49, configName: "space", displayName: "Space", aliases: ["spacebar", "␣"]),
        KeyEntry(code: 51, configName: "delete", displayName: "⌫", aliases: ["backspace", "⌫"]),
        KeyEntry(code: 117, configName: "forwarddelete", displayName: "⌦", aliases: ["del", "⌦"]),
        KeyEntry(code: 115, configName: "home", displayName: "Home", aliases: ["↖"]),
        KeyEntry(code: 119, configName: "end", displayName: "End", aliases: ["↘"]),
        KeyEntry(code: 116, configName: "pageup", displayName: "PgUp", aliases: ["pgup", "⇞"]),
        KeyEntry(code: 121, configName: "pagedown", displayName: "PgDn", aliases: ["pgdn", "⇟"]),
        KeyEntry(code: 123, configName: "left", displayName: "←", aliases: ["leftarrow", "←"]),
        KeyEntry(code: 124, configName: "right", displayName: "→", aliases: ["rightarrow", "→"]),
        KeyEntry(code: 125, configName: "down", displayName: "↓", aliases: ["downarrow", "↓"]),
        KeyEntry(code: 126, configName: "up", displayName: "↑", aliases: ["uparrow", "↑"]),

        // Function keys F1-F20
        KeyEntry(code: 122, configName: "f1", displayName: "F1", aliases: []),
        KeyEntry(code: 120, configName: "f2", displayName: "F2", aliases: []),
        KeyEntry(code: 99, configName: "f3", displayName: "F3", aliases: []),
        KeyEntry(code: 118, configName: "f4", displayName: "F4", aliases: []),
        KeyEntry(code: 96, configName: "f5", displayName: "F5", aliases: []),
        KeyEntry(code: 97, configName: "f6", displayName: "F6", aliases: []),
        KeyEntry(code: 98, configName: "f7", displayName: "F7", aliases: []),
        KeyEntry(code: 100, configName: "f8", displayName: "F8", aliases: []),
        KeyEntry(code: 101, configName: "f9", displayName: "F9", aliases: []),
        KeyEntry(code: 109, configName: "f10", displayName: "F10", aliases: []),
        KeyEntry(code: 103, configName: "f11", displayName: "F11", aliases: []),
        KeyEntry(code: 111, configName: "f12", displayName: "F12", aliases: []),
        KeyEntry(code: 105, configName: "f13", displayName: "F13", aliases: []),
        KeyEntry(code: 107, configName: "f14", displayName: "F14", aliases: []),
        KeyEntry(code: 113, configName: "f15", displayName: "F15", aliases: []),
        KeyEntry(code: 106, configName: "f16", displayName: "F16", aliases: []),
        KeyEntry(code: 64, configName: "f17", displayName: "F17", aliases: []),
        KeyEntry(code: 79, configName: "f18", displayName: "F18", aliases: []),
        KeyEntry(code: 80, configName: "f19", displayName: "F19", aliases: []),
        KeyEntry(code: 90, configName: "f20", displayName: "F20", aliases: []),
    ]

    private static let entryByCode: [UInt32: KeyEntry] = {
        Dictionary(uniqueKeysWithValues: keyEntries.map { ($0.code, $0) })
    }()

    private static let codeByName: [String: UInt32] = {
        var map: [String: UInt32] = [:]
        for entry in keyEntries {
            map[entry.configName] = entry.code
            for alias in entry.aliases {
                map[alias.lowercased()] = entry.code
            }
        }
        return map
    }()

    public static func isModifierKeyCode(_ keyCode: UInt32) -> Bool {
        modifierKeyCodes.contains(keyCode)
    }

    public static func isFunctionKey(_ keyCode: UInt32) -> Bool {
        functionKeyCodes.contains(keyCode)
    }

    public enum ValidationError: Equatable, Sendable {
        case escapeForbidden
        case modifierOnly
        case unsupportedKey
        case missingModifier
    }

    public var validationError: ValidationError? {
        if keyCode == Self.escapeKeyCode { return .escapeForbidden }
        if Self.isModifierKeyCode(keyCode) { return .modifierOnly }
        guard Self.entryByCode[keyCode] != nil else { return .unsupportedKey }
        let hasPrimaryModifier = modifiers.contains(.command)
            || modifiers.contains(.control)
            || modifiers.contains(.option)
        return (hasPrimaryModifier || Self.isFunctionKey(keyCode)) ? nil : .missingModifier
    }

    public var isValidGlobalHotKey: Bool {
        validationError == nil
    }

    public var configString: String {
        var parts: [String] = []
        if modifiers.contains(.control) { parts.append("control") }
        if modifiers.contains(.option) { parts.append("option") }
        if modifiers.contains(.shift) { parts.append("shift") }
        if modifiers.contains(.command) { parts.append("command") }
        if let name = Self.entryByCode[keyCode]?.configName {
            parts.append(name)
        }
        return parts.joined(separator: "+")
    }

    public var displayString: String {
        var out = ""
        if modifiers.contains(.control) { out += "⌃" }
        if modifiers.contains(.option) { out += "⌥" }
        if modifiers.contains(.shift) { out += "⇧" }
        if modifiers.contains(.command) { out += "⌘" }
        if let name = Self.entryByCode[keyCode]?.displayName {
            out += name
        }
        return out
    }

    public static func resolveConfig(_ raw: String?) -> ConfigResolution {
        guard let raw else { return .enabled(.defaultToggle) }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || ["none", "off", "disabled"].contains(trimmed.lowercased()) {
            return .disabled
        }
        if let shortcut = parse(trimmed) {
            return .enabled(shortcut)
        }
        return .invalid(trimmed)
    }

    public static func parse(_ raw: String) -> HotKeyShortcut? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.contains("+") {
            return parseDelimited(trimmed)
        }
        return parseSymbolOrSingle(trimmed)
    }

    private static func parseDelimited(_ text: String) -> HotKeyShortcut? {
        var mods: Modifiers = []
        var keyCode: UInt32?

        for rawToken in text.split(separator: "+", omittingEmptySubsequences: false) {
            let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { return nil }
            let lower = token.lowercased()
            if let mod = modifier(for: lower) {
                mods.insert(mod)
            } else if keyCode == nil, let code = Self.codeByName[lower] {
                keyCode = code
            } else {
                return nil
            }
        }

        guard let keyCode else { return nil }
        let shortcut = HotKeyShortcut(keyCode: keyCode, modifiers: mods)
        return shortcut.isValidGlobalHotKey ? shortcut : nil
    }

    private static func parseSymbolOrSingle(_ text: String) -> HotKeyShortcut? {
        var mods: Modifiers = []
        var index = text.startIndex
        while index < text.endIndex {
            let ch = String(text[index])
            guard let mod = modifier(for: ch) else { break }
            mods.insert(mod)
            index = text.index(after: index)
        }
        let remainder = text[index...].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !remainder.isEmpty, let code = Self.codeByName[remainder] else { return nil }
        let shortcut = HotKeyShortcut(keyCode: code, modifiers: mods)
        return shortcut.isValidGlobalHotKey ? shortcut : nil
    }

    private static func modifier(for token: String) -> Modifiers? {
        switch token {
        case "ctrl", "control", "⌃":
            return .control
        case "opt", "option", "alt", "⌥":
            return .option
        case "shift", "⇧":
            return .shift
        case "cmd", "command", "⌘":
            return .command
        default:
            return nil
        }
    }
}
