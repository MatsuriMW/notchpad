import XCTest
@testable import NotchPadCore

final class NotchURLSchemeTests: XCTestCase {
    func testShieldCommands() {
        XCTAssertEqual(NotchURLSchemeParser.parse(URL(string: "notchpad://shield?enabled=1")!), .shield(.enable))
        XCTAssertEqual(NotchURLSchemeParser.parse(URL(string: "notchpad://shield?enabled=true")!), .shield(.enable))
        XCTAssertEqual(NotchURLSchemeParser.parse(URL(string: "notchpad://shield?enabled=on")!), .shield(.enable))
        XCTAssertEqual(NotchURLSchemeParser.parse(URL(string: "notchpad://shield?enabled=0")!), .shield(.disable))
        XCTAssertEqual(NotchURLSchemeParser.parse(URL(string: "notchpad://shield?enabled=false")!), .shield(.disable))
        XCTAssertEqual(NotchURLSchemeParser.parse(URL(string: "notchpad://shield?enabled=off")!), .shield(.disable))
        XCTAssertEqual(NotchURLSchemeParser.parse(URL(string: "notchpad://shield?enabled=toggle")!), .shield(.toggle))
        XCTAssertEqual(NotchURLSchemeParser.parse(URL(string: "notchpad://shield")!), .shield(.toggle))
    }

    func testToggleTabAndStopCue() {
        XCTAssertEqual(NotchURLSchemeParser.parse(URL(string: "notchpad://toggle")!), .toggle)
        XCTAssertEqual(NotchURLSchemeParser.parse(URL(string: "NOTCHPAD://TAB?name=Ideas")!), .selectTab(name: "Ideas"))
        XCTAssertEqual(NotchURLSchemeParser.parse(URL(string: "notchpad://cue?action=stop")!), .stopCue)
    }

    func testRejectsUnknownHostsInvalidValuesAndWriteParams() {
        XCTAssertNil(NotchURLSchemeParser.parse(URL(string: "https://shield?enabled=1")!))
        XCTAssertNil(NotchURLSchemeParser.parse(URL(string: "notchpad://shield?enabled=maybe")!))
        XCTAssertNil(NotchURLSchemeParser.parse(URL(string: "notchpad://shield?enabled=1&path=/etc/passwd")!))
        XCTAssertNil(NotchURLSchemeParser.parse(URL(string: "notchpad://write?file=/tmp/a.md")!))
        XCTAssertNil(NotchURLSchemeParser.parse(URL(string: "notchpad://open?path=/tmp/a.md")!))
        XCTAssertNil(NotchURLSchemeParser.parse(URL(string: "notchpad://tab?name=%20%20")!))
        XCTAssertNil(NotchURLSchemeParser.parse(URL(string: "notchpad://cue?action=start")!))
        XCTAssertNil(NotchURLSchemeParser.parse(URL(string: "notchpad://toggle?extra=1")!))
    }
}
