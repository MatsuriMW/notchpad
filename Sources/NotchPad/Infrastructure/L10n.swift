import Foundation
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 界面语言：先看配置文件里的 "language"，没写就跟系统（系统首选语言是中文就用中文，否则英文）。
/// UI language: the config's "language" if set, otherwise the system's (Chinese if the first
/// preferred language is Chinese, else English). `--lang zh|en` overrides both (for screenshots).
enum L {
    static let zh: Bool = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--lang"), i + 1 < args.count { return args[i + 1].hasPrefix("zh") }
        if let saved = ConfigStore.savedLanguage { return saved.hasPrefix("zh") }
        return Locale.preferredLanguages.first?.hasPrefix("zh") ?? false
    }()

    static func s(_ zh: String, _ en: String) -> String { Self.zh ? zh : en }
}

enum Fmt {
    private static let locale = Locale(identifier: L.zh ? "zh_CN" : "en_US")

    static let time = formatter("HH:mm")
    static let shortMonthDay = formatter(L.zh ? "M/d" : "MMM d")
    static let yearMonth: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f
    }()
    private static let day = formatter(L.zh ? "M月d日 EEE" : "EEE, MMM d")

    static func dayLabel(_ d: Date, boundary: DayBoundary = .midnight, now: Date = Date()) -> String {
        let cal = Calendar.current
        let logicalToday = boundary.logicalDay(for: now, calendar: cal)
        let targetDay = cal.startOfDay(for: d)
        if targetDay == logicalToday { return L.s("今天", "Today") }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: logicalToday), targetDay == yesterday {
            return L.s("昨天", "Yesterday")
        }
        if !boundary.isCustom, let tomorrow = cal.date(byAdding: .day, value: 1, to: logicalToday), targetDay == tomorrow {
            return L.s("明天", "Tomorrow")
        }
        return day.string(from: d)
    }

    /// 9 → 「9月」/ "Sep"
    static func month(_ m: Int) -> String {
        guard (1...12).contains(m) else { return "" }
        return L.zh ? "\(m)月" : formatter("MMM").shortMonthSymbols[m - 1]
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = format
        return f
    }
}

extension DiarySourceConfig {
    var cutoffLabel: String {
        isObsidian ? L.s("日记日切", "Diary rollover") : L.s("备忘录日切", "Notes rollover")
    }

    var shortSourceLabel: String {
        isObsidian ? L.s("日记", "Diary") : L.s("备忘录", "Notes")
    }

    var fullSourceLabel: String {
        isObsidian ? L.s("Obsidian 日记", "Obsidian diary") : L.s("macOS 备忘录", "Apple Notes")
    }

    var targetDayMenuTitle: String {
        isObsidian ? L.s("目标日记", "Target Diary") : L.s("目标备忘录", "Target Note")
    }

    var accentColor: Color {
        isObsidian ? Theme.cyan : Theme.green
    }
}

extension DiaryTaskOrigin {
    var badgeLabel: String {
        switch self {
        case .obsidian: return L.s("日记", "Diary")
        case .appleNotes: return L.s("备忘录", "Notes")
        }
    }

    var badgeColor: Color {
        switch self {
        case .obsidian: return Theme.cyan
        case .appleNotes: return Theme.green
        }
    }

    var openInAppLabel: String {
        switch self {
        case .obsidian: return L.s("在 Obsidian 中打开", "Open in Obsidian")
        case .appleNotes: return L.s("在备忘录中打开", "Open in Notes")
        }
    }

    var openSourceHelpLabel: String {
        switch self {
        case .obsidian: return L.s("在 Obsidian 中打开原文件", "Open source file in Obsidian")
        case .appleNotes: return L.s("在备忘录中打开原笔记", "Open source note in Apple Notes")
        }
    }

    var markDoneHelpLabel: String {
        switch self {
        case .obsidian: return L.s("写回日记：标记 DONE", "Mark DONE in diary")
        case .appleNotes: return L.s("写回备忘录：标记 DONE", "Mark DONE in note")
        }
    }

    var moveToTomorrowMenuLabel: String {
        switch self {
        case .obsidian: return L.s("移到明天日记", "Move to Tomorrow's Diary")
        case .appleNotes: return L.s("移到明天备忘录", "Move to Tomorrow's Note")
        }
    }

    var movedToTomorrowToast: String {
        switch self {
        case .obsidian: return L.s("已移到明天日记", "Moved to tomorrow's diary")
        case .appleNotes: return L.s("已移到明天备忘录", "Moved to tomorrow's note")
        }
    }
}

extension ObsidianWriteError {
    func displayMessage(for source: DiarySourceConfig) -> String {
        switch self {
        case .lineChanged:
            return L.s("原文已变更，未写入", "Line changed — nothing was written")
        case .hasChildren(let count):
            return L.s("该条目下有 \(count) 行子内容，需确认后删除", "Confirm deletion including \(count) child line(s)")
        case .fileUnreadable(let detail):
            return source.isObsidian
                ? L.s("读不到日记文件：\(detail)", "Couldn't read diary file: \(detail)")
                : L.s("读不到备忘录：\(detail)", "Couldn't read note: \(detail)")
        case .writeFailed(let detail):
            return L.s("写入失败：\(detail)", "Write failed: \(detail)")
        }
    }
}
