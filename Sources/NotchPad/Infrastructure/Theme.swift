import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 黑底 + 柔和白字 + 低饱和哑光强调色。tab 和分段的颜色可以在配置文件里改，旧版高饱和色会自动柔化。
/// Dark panel, soft white text, muted matte accents. Custom tab/section hex colors can be set in config; legacy neon hexes are softened automatically.
enum Theme {
    static let text = Color.white.opacity(0.90)
    static let dim = Color.white.opacity(0.48)
    static let faint = Color.white.opacity(0.30)
    static let field = Color.white.opacity(0.065)
    static let hover = Color.white.opacity(0.055)
    static let hairline = Color.white.opacity(0.08)

    static let green = Color(hex: ThemeColorTone.greenHex)!
    static let cyan = Color(hex: ThemeColorTone.cyanHex)!
    static let pink = Color(hex: ThemeColorTone.pinkHex)!
    static let amber = Color(hex: ThemeColorTone.amberHex)!
    static let violet = Color(hex: ThemeColorTone.violetHex)!
    static let gray = Color(hex: ThemeColorTone.grayHex)!

    /// Semantic task keyword colors aligned with `logseq-style-tasks`.
    static let taskTodo = taskColor(for: .todo)
    static let taskDoing = taskColor(for: .doing)
    static let taskDone = taskColor(for: .done)

    /// 配置里没写颜色时，tab 按顺序用这几个 / fallback tab colors, in order
    static let tabAccents = [green, cyan, pink, amber, violet]
    /// 配置里没写颜色时，分段按顺序用这几个 / fallback section colors, in order
    static let sectionColors = [pink, amber, violet, gray]

    static func taskColor(for category: TaskKeywordCategory) -> Color {
        let rgb = TaskKeywordPalette.rgb(for: category)
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    static func taskKeywordColor(_ keyword: String, fallback: Color = taskTodo) -> Color {
        guard let rgb = TaskKeywordPalette.rgb(forKeyword: keyword) else { return fallback }
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    /// 将配置或系统日历里的 hex 转为柔化后的显示色；无效时回退 fallback。
    static func accentColor(hex: String?, fallback: Color) -> Color {
        guard let rgb = ThemeColorTone.softenedRGB(hex: hex) else { return fallback }
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }
}

extension Color {
    /// "#68C28E" or "68C28E" — kept fileprivate so callers always go through `Theme.accentColor(hex:fallback:)`.
    fileprivate init?(hex: String?) {
        guard let rgb = ThemeColorTone.parseHex(hex) else { return nil }
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b)
    }
}
