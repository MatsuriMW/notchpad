import AppKit
import Foundation

/// 配置文件：~/Library/Application Support/NotchPad/config.json
struct AppConfig: Codable, Equatable {
    var language: String?
    var tabs: [TabSpec]
    var panel: PanelSpec?
    /// Obsidian 日记任务抓取配置
    var obsidian: ObsidianSpec?
}

struct PanelSpec: Codable, Equatable {
    var width: Double?
    var height: Double?
}

struct ObsidianSpec: Codable, Equatable {
    var vault: String
    var diaryFolder: String?
    var dateFormat: String?
    var days: Int?
    var dayPresets: [Int]?
    var openKeywords: [String]?
    var doneKeywords: [String]?
    var readLogseqTasksConfig: Bool?

    var resolvedVaultPath: String { NSString(string: vault).expandingTildeInPath }
    var resolvedDiaryFolder: String { diaryFolder ?? "日记" }
    var resolvedDateFormat: String { dateFormat ?? "YYYY_MM_DD" }
    var resolvedDays: Int { max(1, days ?? 1) }
    var resolvedDayPresets: [Int] {
        let presets = (dayPresets ?? [1, 3, 7]).filter { $0 >= 1 }
        return presets.isEmpty ? [1, 3, 7] : Array(Set(presets)).sorted()
    }
}

struct TabSpec: Codable, Equatable {
    enum Kind: String, Codable {
        case todo
        case pipeline
        case sections
        case done
        case jots
    }

    var type: Kind
    var title: String
    var color: String?
    var placeholder: String?
    /// pipeline
    var stages: [ListSpec]?
    var doneTitle: String?
    var showDone: Bool?
    /// sections / todo
    var sections: [ListSpec]?
    var pinned: PinnedSpec?
    /// done
    var days: Int?
    /// jots
    var folder: String?

    var folderName: String { folder ?? title }
}

struct ListSpec: Codable, Equatable {
    var title: String
    var list: String?
    var color: String?

    var listName: String { list ?? title }
}

struct PinnedSpec: Codable, Equatable {
    var title: String?
    var file: String
    var heading: String

    var path: String {
        if file.hasPrefix("/") || file.hasPrefix("~") { return NSString(string: file).expandingTildeInPath }
        return ConfigStore.dir.appendingPathComponent(file).path
    }
}

enum ConfigStore {
    struct Loaded {
        var config: AppConfig
        var notice: String?
    }

    static let presets = ["creator", "student", "minimal"]

    static func presetTitle(_ name: String) -> String {
        switch name {
        case "creator": L.s("创作者：选题 / 随手记 / Todo", "Creator: Ideas / Jots / Todo")
        case "student": L.s("学生：作业 / 灵感 / Todo", "Student: Assignments / Ideas / Todo")
        case "minimal": L.s("极简：待办 / 随手记", "Minimal: To Do / Jots")
        default: name
        }
    }

    static var dir: URL {
        if let custom = ProcessInfo.processInfo.environment["NOTCHPAD_CONFIG_DIR"] {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/NotchPad", isDirectory: true)
    }
    static var file: URL { dir.appendingPathComponent("config.json") }
    static var backup: URL { dir.appendingPathComponent("config.backup.json") }

    static func load() -> Loaded {
        guard FileManager.default.fileExists(atPath: file.path) else {
            write(preset: "creator")
            return preset("creator")
        }
        do {
            let data = try Data(contentsOf: file)
            let config = try decode(data)
            return Loaded(config: config, notice: nil)
        } catch {
            let fallback = preset("creator").config
            return Loaded(config: fallback, notice: L.s(
                "配置文件有误，先用默认配置。\(describe(error))",
                "Couldn't read config.json, using the default for now. \(describe(error))"))
        }
    }

    static func preset(_ name: String) -> Loaded {
        let lang = L.zh ? "zh" : "en"
        if let url = Bundle.main.url(forResource: "\(name).\(lang)", withExtension: "json", subdirectory: "presets"),
           let data = try? Data(contentsOf: url), let config = try? decode(data) {
            return Loaded(config: config)
        }
        return Loaded(config: builtIn)
    }

    static func write(preset name: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if fm.fileExists(atPath: file.path) {
            try? fm.removeItem(at: backup)
            try? fm.copyItem(at: file, to: backup)
        }
        let lang = L.zh ? "zh" : "en"
        if let url = Bundle.main.url(forResource: "\(name).\(lang)", withExtension: "json", subdirectory: "presets") {
            try? Data(contentsOf: url).write(to: file)
        } else if let data = try? JSONEncoder.pretty.encode(builtIn) {
            try? data.write(to: file)
        }
        ensurePinnedTemplates(preset(name).config)
    }

    static var savedLanguage: String? {
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: Data(straightenQuotes(data).utf8)) as? [String: Any]
        else { return nil }
        return json["language"] as? String
    }

    static func setLanguage(_ code: String) {
        _ = load()
        guard var text = try? String(contentsOf: file, encoding: .utf8) else { return }
        text = straightenQuotes(Data(text.utf8))
        if let r = text.range(of: #""language"\s*:\s*"[^"]*""#, options: .regularExpression) {
            text.replaceSubrange(r, with: "\"language\": \"\(code)\"")
        } else if let brace = text.firstIndex(of: "{") {
            text.insert(contentsOf: "\n  \"language\": \"\(code)\",", at: text.index(after: brace))
        }
        try? text.write(to: file, atomically: true, encoding: .utf8)
    }

    static func modificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }

    static func ensurePinnedTemplates(_ config: AppConfig) {
        for spec in config.tabs.compactMap(\.pinned) {
            let path = spec.path
            guard path.hasPrefix(dir.path), !FileManager.default.fileExists(atPath: path) else { continue }
            let month = { let f = DateFormatter(); f.dateFormat = "yyyy-MM"; return f.string(from: Date()) }()
            let text = L.s("""
            # 目标

            刘海里 Todo 顶上的「置顶卡片」读的就是下面这一节。
            每行一条，前面可以用【】加一个标签。标题里写上年月，过了这个月会提醒你更新。

            ## \(spec.heading) (\(month))
            - 【示例】把这一行改成你这个月最重要的事
            - 【IP】每周发两条内容

            """, """
            # Goals

            The pinned card at the top of the Todo tab shows the section below.
            One item per line; add a tag in [brackets] if you like. Keep the year-month in
            the heading and NotchPad will remind you when the month is over.

            ## \(spec.heading) (\(month))
            - [Example] Replace this with the most important thing this month
            - [Content] Publish twice a week

            """)
            try? text.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    private static func decode(_ data: Data) throws -> AppConfig {
        normalize(try JSONDecoder().decode(AppConfig.self, from: Data(straightenQuotes(data).utf8)))
    }

    private static func straightenQuotes(_ data: Data) -> String {
        var text = String(decoding: data, as: UTF8.self)
        for (curly, straight) in [("\u{201C}", "\""), ("\u{201D}", "\""), ("\u{2018}", "'"), ("\u{2019}", "'")] {
            text = text.replacingOccurrences(of: curly, with: straight)
        }
        return text
    }

    private static func normalize(_ config: AppConfig) -> AppConfig {
        var c = config
        c.tabs = Array(c.tabs.prefix(5)).map { tab in
            var t = tab
            if t.type == .pipeline, (t.stages ?? []).isEmpty { t.stages = [ListSpec(title: t.title)] }
            if t.type == .sections, (t.sections ?? []).isEmpty { t.sections = [ListSpec(title: t.title)] }
            return t
        }
        if c.tabs.isEmpty { c.tabs = builtIn.tabs }
        return c
    }

    private static func describe(_ error: Error) -> String {
        if case DecodingError.dataCorrupted(let ctx) = error {
            return (ctx.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String ?? ctx.debugDescription
        }
        if case DecodingError.keyNotFound(let key, _) = error { return L.s("缺少「\(key.stringValue)」", "Missing “\(key.stringValue)”") }
        if case DecodingError.typeMismatch(_, let ctx) = error { return ctx.debugDescription }
        if case DecodingError.valueNotFound(_, let ctx) = error { return ctx.debugDescription }
        return error.localizedDescription
    }

    private static let builtIn = AppConfig(tabs: [
        TabSpec(type: .sections, title: L.s("待办", "To Do"), sections: [ListSpec(title: L.s("待办", "To Do"))]),
        TabSpec(type: .jots, title: L.s("随手记", "Jots"), folder: L.s("随手记", "Quick Jots")),
    ])
}

extension JSONEncoder {
    static var pretty: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }
}
