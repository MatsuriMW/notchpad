import XCTest
@testable import NotchPadCore

final class PinnedMarkdownParserTests: XCTestCase {
    func testParsesHeadingMonthTagsDoneAndStopsAtNextHeading() {
        let doc = """
        ---
        title: Goals
        ---
        ```markdown
        ## This Month (2025-01)
        - [Fake] Ignore fenced example
        ```

        ## This Month (2026-12)
        - 【内容】每周发两条视频
        - [Learning] Finish editing course
        - [x] [Health] Walk 30 min daily
        - Plain item without tag

        ## Next Section
        - [Other] Should not be included
        """

        let parsed = PinnedMarkdownParser.parse(doc, heading: "This Month")
        XCTAssertEqual(parsed.month, "2026-12")
        XCTAssertEqual(parsed.items.count, 4)

        XCTAssertEqual(parsed.items[0].tag, "内容")
        XCTAssertEqual(parsed.items[0].text, "每周发两条视频")
        XCTAssertFalse(parsed.items[0].done)

        XCTAssertEqual(parsed.items[1].tag, "Learning")
        XCTAssertEqual(parsed.items[1].text, "Finish editing course")
        XCTAssertFalse(parsed.items[1].done)

        XCTAssertEqual(parsed.items[2].tag, "Health")
        XCTAssertEqual(parsed.items[2].text, "Walk 30 min daily")
        XCTAssertTrue(parsed.items[2].done)

        XCTAssertNil(parsed.items[3].tag)
        XCTAssertEqual(parsed.items[3].text, "Plain item without tag")

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let sameMonth = cal.date(from: DateComponents(year: 2026, month: 12, day: 24))!
        let nextMonth = cal.date(from: DateComponents(year: 2027, month: 1, day: 2))!
        XCTAssertFalse(parsed.isStale(referenceDate: sameMonth, calendar: cal))
        XCTAssertTrue(parsed.isStale(referenceDate: nextMonth, calendar: cal))
    }

    func testMissingHeadingReturnsEmptyList() {
        let doc = "## Unrelated\n- One item\n"
        let parsed = PinnedMarkdownParser.parse(doc, heading: "This Month")
        XCTAssertNil(parsed.month)
        XCTAssertTrue(parsed.items.isEmpty)
        XCTAssertFalse(parsed.isStale())
    }
}
