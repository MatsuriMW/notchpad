import Combine
import XCTest
@testable import NotchPad

final class CalendarStateTests: XCTestCase {
    @MainActor
    func testFirstReadySnapshotIncludesEventsBeforeAdvertisingFreeTime() async {
        let calendar = CalendarState(backend: DemoCalendar(), initialDays: 1, presets: [1, 7], demo: true)
        calendar.specProvider = { TabSpec(type: .calendar, title: "Test", calendars: ["cal-main"]) }
        var sawPlaceholder = false
        let observer = calendar.objectWillChange.sink {
            if calendar.state == .ready && calendar.events.isEmpty { sawPlaceholder = true }
        }
        await calendar.connect()
        observer.cancel()
        XCTAssertFalse(sawPlaceholder)
        XCTAssertEqual(calendar.state, .ready)
        XCTAssertFalse(calendar.filteredEvents().isEmpty)
        XCTAssertEqual(calendar.trackedCalendars(for: calendar.specProvider()).map(\.id), ["cal-main"])
    }
}
