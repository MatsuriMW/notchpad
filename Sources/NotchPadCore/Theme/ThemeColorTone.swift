import Foundation

/// Pure-Foundation sRGB color value in `[0, 1]`.
public struct RGBColor: Equatable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }
}

/// Softened native dark-mode palette and legacy neon hex toning rules.
public enum ThemeColorTone {
    public static let greenHex = "#68C28E"
    public static let cyanHex = "#6FB6CC"
    public static let pinkHex = "#D47E9E"
    public static let amberHex = "#D6B46A"
    public static let violetHex = "#9E8EC9"
    public static let grayHex = "#8F9299"

    private static let legacyNeonMap: [String: String] = [
        "42FF8C": greenHex,
        "4DD9FF": cyanHex,
        "FF61B3": pinkHex,
        "FFCC47": amberHex,
        "B399FF": violetHex,
        "9E9E9E": grayHex,
    ]

    public static func parseHex(_ hex: String?) -> RGBColor? {
        guard let normalized = normalizeHexKey(hex),
              let value = UInt32(normalized, radix: 16)
        else { return nil }
        return RGBColor(
            r: Double((value >> 16) & 0xFF) / 255.0,
            g: Double((value >> 8) & 0xFF) / 255.0,
            b: Double(value & 0xFF) / 255.0
        )
    }

    public static func softenedRGB(hex: String?) -> RGBColor? {
        guard let key = normalizeHexKey(hex) else { return nil }
        if let mapped = legacyNeonMap[key] {
            return parseHex(mapped)
        }
        guard let rgb = parseHex(key) else { return nil }
        let (h, s, b) = rgbToHSB(rgb)
        if s <= 0.52 && b <= 0.85 {
            return rgb
        }
        let nextS = s <= 0.52 ? s : 0.52 + (s - 0.52) * 0.22
        let nextB = min(b, 0.84)
        return hsbToRGB(h: h, s: nextS, b: nextB)
    }

    public static func rgbToHSB(_ rgb: RGBColor) -> (h: Double, s: Double, b: Double) {
        let r = min(max(rgb.r, 0), 1)
        let g = min(max(rgb.g, 0), 1)
        let b = min(max(rgb.b, 0), 1)
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let delta = maxC - minC

        let brightness = maxC
        let saturation = maxC == 0 ? 0 : delta / maxC
        var hue: Double = 0

        if delta > 0 {
            if maxC == r {
                hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxC == g {
                hue = ((b - r) / delta) + 2
            } else {
                hue = ((r - g) / delta) + 4
            }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        return (h: hue, s: saturation, b: brightness)
    }

    public static func hsbToRGB(h: Double, s: Double, b: Double) -> RGBColor {
        let sat = min(max(s, 0), 1)
        let val = min(max(b, 0), 1)
        if sat == 0 {
            return RGBColor(r: val, g: val, b: val)
        }
        let wrappedH = (h - floor(h)) * 6.0
        let sector = Int(floor(wrappedH)) % 6
        let f = wrappedH - floor(wrappedH)
        let p = val * (1 - sat)
        let q = val * (1 - sat * f)
        let t = val * (1 - sat * (1 - f))

        switch sector {
        case 0: return RGBColor(r: val, g: t, b: p)
        case 1: return RGBColor(r: q, g: val, b: p)
        case 2: return RGBColor(r: p, g: val, b: t)
        case 3: return RGBColor(r: p, g: q, b: val)
        case 4: return RGBColor(r: t, g: p, b: val)
        default: return RGBColor(r: val, g: p, b: q)
        }
    }

    private static func normalizeHexKey(_ hex: String?) -> String? {
        guard var s = hex?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, s.allSatisfy(\.isHexDigit) else { return nil }
        return s.uppercased()
    }
}
