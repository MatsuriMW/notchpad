import Foundation
import XCTest
@testable import NotchPadCore

final class DayAmbientTimelineTests: XCTestCase {
    let f = HorizonFixture()
    let cutoff = DayBoundary(hour: 7)

    func testCutoffIsOnlyAMarker() {
        let events = [f.event("early", 1, 2), f.event("day", 9, 10)]
        let base = f.timelines(events, hour: 6)
        let marked = f.timelines(events, hour: 6, cutoff: cutoff)
        XCTAssertEqual(marked[0].entries.map(\.id), ["ev:early", "now", "day-cutoff", "ev:day"])
        XCTAssertEqual(marked.map(\.totalEventCount), base.map(\.totalEventCount))
        XCTAssertEqual(marked[0].entries.filter { $0.id != "day-cutoff" }, base[0].entries)
        XCTAssertEqual(marked[1], base[1])
    }

    func testLongestGapExcludesElapsedTimeAndMergesOverlaps() {
        let events = [f.event("all", 0, 24, allDay: true), f.event("a", 9, 12), f.event("b", 11, 14),
                      f.event("c", 12, 13), f.event("long", 20, 34)]
        let snap = DayAmbientTimelineBuilder.build(today: f.timelines(events)[0], now: f.at(10),
                                                   boundary: cutoff, calendar: f.calendar)
        XCTAssertEqual(snap.busy, [DateInterval(start: f.at(9), end: f.at(14)), DateInterval(start: f.at(20), end: f.at(24))])
        XCTAssertEqual(snap.longestFree, DateInterval(start: f.at(14), end: f.at(20)))
        XCTAssertEqual(snap.cutoff, f.at(7))
        XCTAssertEqual(snap.fraction(f.at(12)), 0.5)
    }

    func testEmptyFullAndTiedDays() {
        func snapshot(_ events: [CalendarEvent]) -> DayAmbientSnapshot {
            DayAmbientTimelineBuilder.build(today: f.timelines(events)[0], now: f.at(8), boundary: .midnight, calendar: f.calendar)
        }
        XCTAssertNil(snapshot([]).cutoff)
        XCTAssertEqual(snapshot([]).longestFree, DateInterval(start: f.at(8), end: f.at(24)))
        XCTAssertNil(snapshot([f.event("trip", -3, 26)]).longestFree)
        XCTAssertEqual(snapshot([f.event("mid", 14, 18)]).longestFree, DateInterval(start: f.at(8), end: f.at(14)))
        XCTAssertEqual(TimelineGutterBand(.past), .elapsed)
        XCTAssertEqual(TimelineGutterBand(.ongoing(progress: 0.5, remainingMinutes: 1)), .live)
        XCTAssertEqual(TimelineGutterBand(.upcoming(startsInMinutes: 2)), .upcoming)
    }
}
