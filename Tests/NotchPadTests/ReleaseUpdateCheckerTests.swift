import XCTest
@testable import NotchPadCore

final class ReleaseUpdateCheckerTests: XCTestCase {
    func testSemanticVersionParsingAndComparison() {
        let v180 = SemanticVersion("v1.8.0")
        let v181 = SemanticVersion("1.8.1")
        let v190 = SemanticVersion("1.9")
        let v190Beta = SemanticVersion("1.9.0-beta.1")
        let v190Beta2 = SemanticVersion("1.9.0-beta.2")

        XCTAssertNotNil(v180)
        XCTAssertNotNil(v181)
        XCTAssertEqual(v190?.displayString, "1.9.0")
        XCTAssertTrue(ReleaseUpdateParser.isNewer(v181!, than: v180!))
        XCTAssertTrue(ReleaseUpdateParser.isNewer(v190!, than: v181!))
        XCTAssertTrue(v190Beta! < v190Beta2!)
        XCTAssertTrue(v190Beta2! < v190!)
        XCTAssertFalse(ReleaseUpdateParser.isNewer(v180!, than: v180!))

        XCTAssertNil(SemanticVersion("invalid"))
        XCTAssertNil(SemanticVersion("v1"))
        XCTAssertNil(SemanticVersion("1.2.3-"))
        XCTAssertNil(SemanticVersion("+1.2.3"))
        XCTAssertNil(SemanticVersion("1.-2.3"))

        // Leading-zero numeric prerelease tokens must continue comparing later identifiers (strict weak ordering).
        let preA = SemanticVersion("1.0.0-01.a")!
        let preB = SemanticVersion("1.0.0-1.b")!
        XCTAssertTrue(preA < preB)
        XCTAssertFalse(preB < preA)
    }

    func testParseLatestReleaseDecodesValidAndRejectsDraftOrUnsafeURL() {
        let validJSON = """
        {
          "tag_name": "v1.9.0",
          "name": "NotchPad 1.9.0",
          "html_url": "https://github.com/MatsuriMW/notchpad/releases/tag/v1.9.0",
          "draft": false,
          "published_at": "2026-12-26T00:00:00Z"
        }
        """.data(using: .utf8)!
        let info = ReleaseUpdateParser.parseLatestRelease(from: validJSON)
        XCTAssertEqual(info?.tagName, "v1.9.0")
        XCTAssertEqual(info?.version, SemanticVersion(major: 1, minor: 9, patch: 0))
        XCTAssertEqual(info?.title, "NotchPad 1.9.0")
        XCTAssertNotNil(info?.publishedAt)

        let draftJSON = """
        {
          "tag_name": "v2.0.0",
          "html_url": "https://github.com/MatsuriMW/notchpad/releases/tag/v2.0.0",
          "draft": true
        }
        """.data(using: .utf8)!
        XCTAssertNil(ReleaseUpdateParser.parseLatestRelease(from: draftJSON))

        let badSchemeJSON = """
        {
          "tag_name": "v2.0.0",
          "html_url": "javascript:alert(1)",
          "draft": false
        }
        """.data(using: .utf8)!
        XCTAssertNil(ReleaseUpdateParser.parseLatestRelease(from: badSchemeJSON))

        let httpJSON = """
        {
          "tag_name": "v2.0.0",
          "html_url": "http://github.com/MatsuriMW/notchpad/releases/tag/v2.0.0",
          "draft": false
        }
        """.data(using: .utf8)!
        XCTAssertNil(ReleaseUpdateParser.parseLatestRelease(from: httpJSON))

        let hostlessJSON = """
        {
          "tag_name": "v2.0.0",
          "html_url": "https://",
          "draft": false
        }
        """.data(using: .utf8)!
        XCTAssertNil(ReleaseUpdateParser.parseLatestRelease(from: hostlessJSON))

        // Malformed repo must fall back safely instead of force-unwrapping nil.
        XCTAssertEqual(
            ReleaseUpdateParser.releasesPageURL(repo: "bad repo\nname").absoluteString,
            "https://github.com/\(ReleaseUpdateParser.defaultRepo)/releases"
        )
    }
}
