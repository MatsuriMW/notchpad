import XCTest
@testable import NotchPadCore

final class ThemeColorToneTests: XCTestCase {
    func testLegacyNeonHexesMapToSoftenedPalette() {
        let mappings: [(String, String)] = [
            ("#42FF8C", ThemeColorTone.greenHex),
            ("42ff8c", ThemeColorTone.greenHex),
            ("#4DD9FF", ThemeColorTone.cyanHex),
            ("#FF61B3", ThemeColorTone.pinkHex),
            ("#FFCC47", ThemeColorTone.amberHex),
            ("#B399FF", ThemeColorTone.violetHex),
            ("#9E9E9E", ThemeColorTone.grayHex),
        ]
        for (legacy, expectedHex) in mappings {
            XCTAssertEqual(
                ThemeColorTone.softenedRGB(hex: legacy),
                ThemeColorTone.parseHex(expectedHex),
                "Expected \(legacy) to map to \(expectedHex)"
            )
        }
    }

    func testSoftenedPaletteIsIdempotent() {
        let palette = [
            ThemeColorTone.greenHex,
            ThemeColorTone.cyanHex,
            ThemeColorTone.pinkHex,
            ThemeColorTone.amberHex,
            ThemeColorTone.violetHex,
            ThemeColorTone.grayHex,
        ]
        for hex in palette {
            XCTAssertEqual(ThemeColorTone.softenedRGB(hex: hex), ThemeColorTone.parseHex(hex))
        }
    }

    func testCompressesArbitrarySaturatedHexes() {
        for hex in ["#FF0000", "#00FF00", "#3B82F6"] {
            guard let rgb = ThemeColorTone.softenedRGB(hex: hex) else {
                return XCTFail("Expected valid RGB for \(hex)")
            }
            let (_, s, b) = ThemeColorTone.rgbToHSB(rgb)
            XCTAssertLessThanOrEqual(s, 0.65, "Saturation too high for \(hex): \(s)")
            XCTAssertLessThanOrEqual(b, 0.85, "Brightness too high for \(hex): \(b)")
        }
    }

    func testRejectsInvalidHexStrings() {
        XCTAssertNil(ThemeColorTone.parseHex(nil))
        XCTAssertNil(ThemeColorTone.parseHex(""))
        XCTAssertNil(ThemeColorTone.parseHex("#FFF"))
        XCTAssertNil(ThemeColorTone.parseHex("#ZZZZZZ"))
        XCTAssertNil(ThemeColorTone.softenedRGB(hex: "invalid"))
    }
}
