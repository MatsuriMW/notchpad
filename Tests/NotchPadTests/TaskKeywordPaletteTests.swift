import XCTest
@testable import NotchPadCore

final class TaskKeywordPaletteTests: XCTestCase {
    func testAll14GroupsAndAliasesMapToExactHexes() {
        let expected: [String: String] = [
            "TODO": "#5C86B4",
            "LATER": "#5C86B4",
            "TODO4AI": "#6B7EC4",
            "TODOFORAI": "#6B7EC4",
            "TODO2AI": "#6B7EC4",
            "TODOTOAI": "#6B7EC4",
            "DOING": "#C8635F",
            "NOW": "#C8635F",
            "IN-PROGRESS": "#C8635F",
            "DONE": "#629C7F",
            "YES": "#629C7F",
            "PAUSE": "#B39A3E",
            "PAUSED": "#B39A3E",
            "WAITING": "#8F7FB6",
            "WAIT": "#8F7FB6",
            "MAYBE": "#8F7FB6",
            "SUSPENDED": "#A17F66",
            "CANCELLED": "#A4A8AC",
            "CANCELED": "#A4A8AC",
            "NO": "#A4A8AC",
            "FAILED": "#93606B",
            "ERRORED": "#93606B",
            "TOREVIEW": "#6FA9B8",
            "NEEDOK": "#BF7A45",
            "HITLIMIT": "#8A5A8C",
            "QUEUED": "#6F86A8",
            "DELEGATED": "#5B9690",
        ]

        for (keyword, hex) in expected {
            XCTAssertEqual(TaskKeywordPalette.hex(forKeyword: keyword), hex, "Unexpected hex for \(keyword)")
            XCTAssertNotNil(TaskKeywordPalette.category(for: keyword), "Missing category for \(keyword)")
            XCTAssertNotNil(TaskKeywordPalette.rgb(forKeyword: keyword), "Missing RGB for \(keyword)")
        }
    }

    func testCaseInsensitiveTrimmedLookupAndUnknownRejection() {
        XCTAssertEqual(TaskKeywordPalette.category(for: " doing "), .doing)
        XCTAssertEqual(TaskKeywordPalette.hex(forKeyword: "Done"), "#629C7F")
        XCTAssertEqual(TaskKeywordPalette.hex(forKeyword: "toReview\t"), "#6FA9B8")

        XCTAssertNil(TaskKeywordPalette.category(for: ""))
        XCTAssertNil(TaskKeywordPalette.category(for: "   "))
        XCTAssertNil(TaskKeywordPalette.category(for: "UNKNOWN"))
        XCTAssertNil(TaskKeywordPalette.hex(forKeyword: "CUSTOM"))
        XCTAssertNil(TaskKeywordPalette.rgb(forKeyword: "CUSTOM"))
    }

    func testAllCategoriesResolveValidRGBChannels() {
        for category in TaskKeywordCategory.allCases {
            let rgb = TaskKeywordPalette.rgb(for: category)
            XCTAssertTrue((0.0...1.0).contains(rgb.r), "Invalid r for \(category)")
            XCTAssertTrue((0.0...1.0).contains(rgb.g), "Invalid g for \(category)")
            XCTAssertTrue((0.0...1.0).contains(rgb.b), "Invalid b for \(category)")
        }
    }

    func testPrimaryTaskHexesPassThroughThemeSofteningUnmodified() {
        XCTAssertEqual(
            ThemeColorTone.softenedRGB(hex: TaskKeywordPalette.todoHex),
            ThemeColorTone.parseHex(TaskKeywordPalette.todoHex)
        )
        XCTAssertEqual(
            ThemeColorTone.softenedRGB(hex: TaskKeywordPalette.doneHex),
            ThemeColorTone.parseHex(TaskKeywordPalette.doneHex)
        )
    }
}
