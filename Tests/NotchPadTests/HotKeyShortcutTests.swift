import XCTest
@testable import NotchPadCore

final class HotKeyShortcutTests: XCTestCase {
    func testDefaultShortcutRoundTrips() {
        let def = HotKeyShortcut.defaultToggle
        XCTAssertEqual(def.keyCode, 45)
        XCTAssertEqual(def.modifiers, [.option, .shift])
        XCTAssertEqual(def.configString, "option+shift+n")
        XCTAssertEqual(def.displayString, "⌥⇧N")
        XCTAssertEqual(HotKeyShortcut.parse(def.configString), def)
        XCTAssertEqual(HotKeyShortcut.parse(def.displayString), def)
    }

    func testParsesDelimitedAndSymbolFormats() {
        let cases: [(String, HotKeyShortcut)] = [
            ("ctrl+opt+space", HotKeyShortcut(keyCode: 49, modifiers: [.control, .option])),
            ("cmd+shift+k", HotKeyShortcut(keyCode: 40, modifiers: [.command, .shift])),
            ("Command + Alt + Return", HotKeyShortcut(keyCode: 36, modifiers: [.command, .option])),
            ("⌃⌥Space", HotKeyShortcut(keyCode: 49, modifiers: [.control, .option])),
            ("⌘⇧N", HotKeyShortcut(keyCode: 45, modifiers: [.command, .shift])),
            ("⌥+/", HotKeyShortcut(keyCode: 44, modifiers: [.option])),
            ("f12", HotKeyShortcut(keyCode: 111, modifiers: [])),
            ("option+f5", HotKeyShortcut(keyCode: 96, modifiers: [.option])),
        ]
        for (raw, expected) in cases {
            XCTAssertEqual(HotKeyShortcut.parse(raw), expected, "Failed to parse \(raw)")
        }
    }

    func testResolveConfigHandlesDefaultDisabledAndInvalid() {
        XCTAssertEqual(HotKeyShortcut.resolveConfig(nil), .enabled(.defaultToggle))
        XCTAssertEqual(HotKeyShortcut.resolveConfig(""), .disabled)
        XCTAssertEqual(HotKeyShortcut.resolveConfig("   "), .disabled)
        XCTAssertEqual(HotKeyShortcut.resolveConfig("off"), .disabled)
        XCTAssertEqual(HotKeyShortcut.resolveConfig("NONE"), .disabled)
        XCTAssertEqual(HotKeyShortcut.resolveConfig("disabled"), .disabled)
        XCTAssertEqual(HotKeyShortcut.resolveConfig("control+option+space"), .enabled(HotKeyShortcut(keyCode: 49, modifiers: [.control, .option])))
        XCTAssertEqual(HotKeyShortcut.resolveConfig("shift+n"), .invalid("shift+n"))
        XCTAssertEqual(HotKeyShortcut.resolveConfig("not-a-key"), .invalid("not-a-key"))
    }

    func testRejectsUnsafeOrIncompleteShortcuts() {
        XCTAssertNil(HotKeyShortcut.parse("n"))
        XCTAssertNil(HotKeyShortcut.parse("shift+n"))
        XCTAssertNil(HotKeyShortcut.parse("space"))
        XCTAssertNil(HotKeyShortcut.parse("cmd+esc"))
        XCTAssertNil(HotKeyShortcut.parse("esc"))
        XCTAssertNil(HotKeyShortcut.parse("cmd+"))
        XCTAssertNil(HotKeyShortcut.parse("option+shift"))
        XCTAssertFalse(HotKeyShortcut(keyCode: 53, modifiers: [.command]).isValidGlobalHotKey)
        XCTAssertEqual(HotKeyShortcut(keyCode: 53, modifiers: [.command]).validationError, .escapeForbidden)
        XCTAssertFalse(HotKeyShortcut(keyCode: 55, modifiers: [.command]).isValidGlobalHotKey)
        XCTAssertEqual(HotKeyShortcut(keyCode: 55, modifiers: [.command]).validationError, .modifierOnly)
        XCTAssertEqual(HotKeyShortcut(keyCode: 999, modifiers: [.command]).validationError, .unsupportedKey)
        XCTAssertEqual(HotKeyShortcut(keyCode: 45, modifiers: [.shift]).validationError, .missingModifier)
        XCTAssertNil(HotKeyShortcut(keyCode: 105, modifiers: []).validationError) // F13
        XCTAssertNil(HotKeyShortcut(keyCode: 90, modifiers: []).validationError) // F20
        XCTAssertTrue(HotKeyShortcut.isModifierKeyCode(55))
        XCTAssertTrue(HotKeyShortcut.isModifierKeyCode(63))
        XCTAssertFalse(HotKeyShortcut.isModifierKeyCode(45))
    }
}
