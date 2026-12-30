import Foundation
import XCTest
@testable import NotchPadCore

struct HorizonFixture {
    let calendar: Calendar
    let day: Date

    init(zone: String = "Asia/Shanghai") {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: zone)!
        calendar = cal
        day = cal.date(from: DateComponents(year: 2026, month: 3, day: 8))!
    }

    func at(_ hour: Double) -> Date { day.addingTimeInterval(hour * 3600) }

    func event(_ id: String, _ start: Double, _ end: Double, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(id: id, eventIdentifier: id, title: id, startDate: at(start), endDate: at(end),
                      isAllDay: allDay, calendarID: "c", calendarTitle: "Test", calendarColorHex: "")
    }

    func timelines(_ events: [CalendarEvent], days: Int = 3, hour: Double = 8,
                   cutoff: DayBoundary = .midnight) -> [CalendarDayTimeline] {
        CalendarTimelineBuilder.build(events: events, days: days, now: at(hour), dayCutoff: cutoff, calendar: calendar)
    }
}

final class HorizonStripTests: XCTestCase {
    let f = HorizonFixture()

    func testAnchorsAndOverlappingEventsWithSearch() {
        let night = f.event("overnight", 23, 25)
        let days = f.timelines([night, f.event("a", 9, 12), f.event("b", 11, 13), f.event("c", 9, 10),
                                f.event("long", 18, 30), f.event("holiday", 24, 72, allDay: true)])
        let strip = HorizonStripBuilder.buildCalendar(days, matches: f.timelines([night]), calendar: f.calendar)
        XCTAssertEqual(strip.bins.map(\.count), [5, 3, 1])
        XCTAssertEqual(strip.bins.map(\.busyMinutes), [300, 60, 0])
        XCTAssertEqual(strip.bins.map(\.matches), [1, 1, 0])
        XCTAssertEqual(strip.bins.map(\.heightRatio), [5.0/24, 0.14, 0])
        XCTAssertEqual(strip.anchors.sorted { $0.first < $1.first },
                       [HorizonAnchorSpan(first: 0, last: 1), HorizonAnchorSpan(first: 1, last: 2)])
        let none = HorizonStripBuilder.buildCalendar(days, matches: f.timelines([]), calendar: f.calendar)
        XCTAssertTrue(none.bins.allSatisfy { $0.matches == 0 })
        XCTAssertEqual(none.bins.map(\.heightRatio), strip.bins.map(\.heightRatio))
    }

    func testMidnightIsExclusiveAndDSTUsesActualLength() {
        let dst = HorizonFixture(zone: "America/Los_Angeles")
        let days = dst.timelines([dst.event("full", 0, 23), dst.event("nested", 10, 17)], days: 1)
        let strip = HorizonStripBuilder.buildCalendar(days, calendar: dst.calendar)
        XCTAssertEqual(strip.bins[0].busyMinutes, 1380)
        XCTAssertEqual(strip.bins[0].heightRatio, 1)
        XCTAssertTrue(strip.anchors.isEmpty)
        let outside = f.timelines([f.event("prev", -10, 4), f.event("short", 23, 26)], days: 1)
        let clipped = HorizonStripBuilder.buildCalendar(outside, calendar: f.calendar)
        XCTAssertEqual(clipped.anchors.count, 1)
        XCTAssertEqual(clipped.bins.first?.busyMinutes, 60)
    }

    func testDoneUsesLogicalDatesAndUnfilteredScale() {
        let strip = HorizonStripBuilder.buildDone(counts: [f.at(-48): 8, f.at(-24): 1], matches: [f.at(-24): 1],
                                                  days: 3, boundary: DayBoundary(hour: 7), now: f.at(4), calendar: f.calendar)
        XCTAssertEqual(strip.bins.map(\.id), ["2026-03-05", "2026-03-06", "2026-03-07"])
        XCTAssertEqual(strip.bins.map(\.matches), [0, 0, 1])
        XCTAssertEqual(strip.bins.map(\.count), [0, 8, 1])
        XCTAssertEqual(strip.bins[1].heightRatio, 1)
        XCTAssertEqual(strip.bins[2].heightRatio, log1p(1.0)/log1p(8.0), accuracy: 1e-8)
    }

    func testDoneSupportsBackfilledSpanDays() {
        let strip = HorizonStripBuilder.buildDone(
            counts: [f.at(-96): 2, f.at(-72): 5, f.at(-48): 1],
            days: 3, spanDays: 4, boundary: DayBoundary(hour: 7), now: f.at(4), calendar: f.calendar
        )
        XCTAssertEqual(strip.bins.map(\.id), ["2026-03-04", "2026-03-05", "2026-03-06", "2026-03-07"])
        XCTAssertEqual(strip.bins.map(\.count), [2, 5, 1, 0])
    }

    func testDenseStripEdgesAndGaps() {
        let layout = HorizonStripLayout(width: 568, count: 365)
        XCTAssertEqual(layout.gap, 0)
        XCTAssertGreaterThan(layout.binWidth, 1.55)
        XCTAssertNil(layout.binIndex(at: -1))
        XCTAssertNil(layout.binIndex(at: 569))
        XCTAssertEqual(layout.binIndex(at: 568), 364)
        XCTAssertNil(HorizonStripLayout(width: 0, count: 1).binIndex(at: 0))
        XCTAssertNil(HorizonStripLayout(width: 568, count: 0).binIndex(at: 0))
    }
}
