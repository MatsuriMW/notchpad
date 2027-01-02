import XCTest
@testable import NotchPadCore

final class SearchQueryTests: XCTestCase {
    func testEmptyAndWhitespaceQueriesMatchEverything() {
        let empty = SearchQuery("")
        let spaces = SearchQuery("   \n\t  ")
        XCTAssertTrue(empty.isEmpty)
        XCTAssertTrue(spaces.isEmpty)
        XCTAssertTrue(empty.matches("anything"))
        XCTAssertTrue(spaces.matches(fields: [nil, ""]))
        XCTAssertEqual(empty.score(primary: "Hello"), 0)
    }

    func testMultiTokenAndMatchingAcrossFields() {
        let q = SearchQuery("outline   sidebar")
        XCTAssertEqual(q.tokens.count, 2)
        XCTAssertTrue(q.matches(fields: ["优化 Outline", "file: sidebar.md"]))
        XCTAssertFalse(q.matches(fields: ["优化 Outline", "other note"]))
        XCTAssertFalse(q.matches(fields: [nil, ""]))
    }

    func testCaseDiacriticAndWidthInsensitivity() {
        XCTAssertTrue(SearchQuery("ＰＲ １４").matches(fields: ["Fix PR #14 layout"]))
        XCTAssertTrue(SearchQuery("cafe").matches(fields: ["Café meeting"]))
        XCTAssertTrue(SearchQuery("刘海记 pr").matches(fields: ["优化刘海记体验", "PR #20"]))
    }

    func testRelevanceScoringPrioritizesExactAndPrefixPrimaryMatches() {
        let q = SearchQuery("outline")
        let exact = q.score(primary: "Outline", secondary: [])
        let prefix = q.score(primary: "Outline Sidebar polish", secondary: [])
        let contains = q.score(primary: "Polish Outline Sidebar", secondary: [])
        let secondaryOnly = q.score(primary: "Polish links", secondary: ["outline-sidebar.md"])
        let miss = q.score(primary: "Unrelated task", secondary: ["diary.md"])

        XCTAssertNotNil(exact)
        XCTAssertNotNil(prefix)
        XCTAssertNotNil(contains)
        XCTAssertNotNil(secondaryOnly)
        XCTAssertNil(miss)

        XCTAssertGreaterThan(exact!, prefix!)
        XCTAssertGreaterThan(prefix!, contains!)
        XCTAssertGreaterThan(contains!, secondaryOnly!)
    }

    func testASCIIFastPathMatchesUnicodeFallbackParity() {
        let q = SearchQuery("theme swift")
        XCTAssertEqual(q.score(primary: "Theme Swift", secondary: []), 100 + 30 + 30)
        XCTAssertEqual(q.score(primary: "Update theme/swift.md", secondary: []), 30 + 30)
        XCTAssertEqual(q.score(primary: "主题 theme/swift.md", secondary: []), 30 + 30)
        XCTAssertEqual(SearchQuery("café").score(primary: "cafe\u{0301} meeting", secondary: []), 40 + 30)
        XCTAssertTrue(SearchQuery("ＡＢＣ").matches(fields: ["abc item"]))
        XCTAssertEqual(SearchQuery("cjk").score(primary: "中文 CJK 测试", secondary: []), 30)
    }
}
