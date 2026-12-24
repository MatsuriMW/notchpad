import AppKit
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 配置文件：~/Library/Application Support/NotchPad/config.json
/// 刘海里有几个 tab、每个 tab 是哪种积木、对应提醒事项的哪个列表 / 备忘录的哪个文件夹，都写在这里。
/// 改完保存，下次展开刘海就生效。格式说明见 docs/config.md。
struct AppConfig: Codable, Equatable {
    /// "zh" 或 "en"；不写就跟系统
    var language: String?
    /// 全局唤醒快捷键（例如 "option+shift+n"；"" 或 "off" 表示关闭；省略则使用默认 ⌥⇧N）
    var hotkey: String?
    var tabs: [TabSpec]
    var panel: PanelSpec?
    /// Obsidian 日记任务抓取配置
    var obsidian: ObsidianSpec?

    var resolvedHotKey: HotKeyShortcut.ConfigResolution {
        HotKeyShortcut.resolveConfig(hotkey)
    }

    var diaryDayBoundary: DayBoundary {
        obsidian?.resolvedDayBoundary ?? .midnight
    }

    var visibleTabs: [TabSpec] {
        let active = tabs.filter(\.isEnabled)
        if !active.isEmpty { return active }
        return tabs.first.map { [$0] } ?? []
    }
}

struct PanelSpec: Codable, Equatable {
    var width: Double?
    var height: Double?
}

struct ObsidianSpec: Codable, Equatable {
    /// Vault 根目录，支持 ~
    var vault: String
    /// 日记目录（相对于 vault），默认 "日记"
    var diaryFolder: String?
    /// 日记文件名日期格式（支持 YYYY/MM/DD），默认 "YYYY_MM_DD"
    var dateFormat: String?
    /// 默认抓取最近几天，默认 1（仅今天）
    var days: Int?
    /// 面板上可快速切换的天数档位，默认 [1, 3, 7]
    var dayPresets: [Int]?
    /// 额外补充的未完成关键词
    var openKeywords: [String]?
    /// 额外补充的已完成关键词
    var doneKeywords: [String]?
    /// 是否自动合并 .obsidian/plugins/logseq-style-tasks/data.json 里的关键词（默认 true）
    var readLogseqTasksConfig: Bool?
    /// 自定义日记日切时间（如 "07:00"）；省略或 "00:00" 表示自然日
    var dayStart: String?

    var resolvedVaultPath: String { NSString(string: vault).expandingTildeInPath }
    var resolvedDiaryFolder: String { diaryFolder ?? "日记" }
    var resolvedDateFormat: String { dateFormat ?? "YYYY_MM_DD" }
    var resolvedDays: Int { DayRangePolicy.diary.clamp(days ?? 1) }
    var resolvedDayPresets: [Int] { DayRangePolicy.diary.normalizePresets(dayPresets) }
    var resolvedDayBoundary: DayBoundary {
        guard let dayStart else { return .midnight }
        return DayBoundary(timeString: dayStart) ?? .midnight
    }
}

struct TabSpec: Codable, Equatable {
    enum Kind: String, Codable {
        /// 统一待办：Obsidian 最近 N 天日记的非 AI 任务 + Apple 提醒事项分段
        case todo
        /// macOS 日历分类追踪与纵向时间轴（按自然日）
        case calendar
        /// GitHub 追踪仓库的 PR & Issue
        case github
        /// 流水线：几段按顺序往下走，最后是「完成」
        case pipeline
        /// 分段清单：几段并列，勾掉就完成
        case sections
        /// 汇总已完成：Obsidian 非 AI DONE + Apple 提醒事项近期完成
        case done
        /// 速记：写进备忘录的一个文件夹
        case jots
    }

    var type: Kind
    var title: String
    var enabled: Bool?
    var color: String?
    var placeholder: String?
    /// pipeline：可选绑定的 Markdown 文件路径（支持 /、~，或相对于 Obsidian Vault / 配置目录）
    var file: String?
    /// pipeline
    var stages: [ListSpec]?
    var doneTitle: String?
    var showDone: Bool?
    /// sections / todo
    var sections: [ListSpec]?
    /// todo / done 单列表对应的提醒事项列表名
    var list: String?
    var pinned: PinnedSpec?
    /// calendar
    var calendars: [String]?
    var dayPresets: [Int]?
    /// github
    var scope: GitHubTrackScope?
    var repos: [String]?
    var excludeRepos: [String]?
    var includeForks: Bool?
    var ghPath: String?
    var refreshInterval: Int?
    var hideBots: Bool?
    /// done / calendar
    var days: Int?
    /// jots
    var folder: String?

    var isEnabled: Bool { enabled ?? true }
    var folderName: String { folder ?? title }

    var boundFile: String? {
        guard let raw = file?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return raw
    }

    func resolvedPipelineFilePath(obsidian: ObsidianSpec?) -> String? {
        guard let raw = boundFile else { return nil }
        if raw.hasPrefix("/") || raw.hasPrefix("~") {
            return NSString(string: raw).expandingTildeInPath
        }
        if let vault = obsidian?.resolvedVaultPath {
            return URL(fileURLWithPath: vault, isDirectory: true).appendingPathComponent(raw).path
        }
        return ConfigStore.dir.appendingPathComponent(raw).path
    }

    var pipelineStages: [MarkdownPipelineStage] {
        (stages ?? []).map {
            MarkdownPipelineStage(title: $0.title, aliases: $0.listName == $0.title ? [] : [$0.listName])
        }
    }

    var resolvedDoneTitle: String {
        doneTitle ?? L.s("完成", "Done")
    }

    var resolvedGitHubScope: GitHubTrackScope { scope ?? .repos }
    var resolvedGitHubIncludeForks: Bool { includeForks ?? true }
    var resolvedGitHubConfig: GitHubTrackConfig {
        GitHubTrackConfig(
            scope: resolvedGitHubScope,
            repos: repos ?? [],
            excludeRepos: excludeRepos ?? [],
            includeForks: resolvedGitHubIncludeForks
        )
    }

    var resolvedCalendarDays: Int { DayRangePolicy.calendar.clamp(days ?? 1) }
    var resolvedCalendarDayPresets: [Int] { DayRangePolicy.calendar.normalizePresets(dayPresets) }
    var resolvedCalendarSelectors: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in calendars ?? [] {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seen.insert(trimmed).inserted {
                out.append(trimmed)
            }
        }
        return out
    }

    var todoListNames: [String] {
        var seen = Set<String>()
        var out: [String] = []
        func appendIfNew(_ raw: String?) {
            guard let name = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty,
                  seen.insert(name).inserted
            else { return }
            out.append(name)
        }
        appendIfNew(list)
        for s in sections ?? [] {
            appendIfNew(s.listName)
        }
        return out
    }

    var primaryTodoListName: String? {
        todoListNames.first
    }
}

struct ListSpec: Codable, Equatable {
    var title: String
    /// 提醒事项里的列表名，不写就和 title 一样
    var list: String?
    var color: String?

    var listName: String { list ?? title }
}

/// 置顶卡片：读一个 Markdown 文件里某个标题下面的列表
struct PinnedSpec: Codable, Equatable {
    var title: String?
    var file: String
    var heading: String

    /// 以 / 或 ~ 开头是完整路径；否则算在配置文件旁边（比如 "goals.md"）
    var path: String {
        if file.hasPrefix("/") || file.hasPrefix("~") { return NSString(string: file).expandingTildeInPath }
        return ConfigStore.dir.appendingPathComponent(file).path
    }
}

enum ConfigStore {
    struct Loaded {
        var config: AppConfig
        /// 配置文件有问题时给用户看的一句话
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

    /// 环境变量 NOTCHPAD_CONFIG_DIR 可以换个地方放配置（测试用）
    static var dir: URL {
        if let custom = ProcessInfo.processInfo.environment["NOTCHPAD_CONFIG_DIR"] {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/NotchPad", isDirectory: true)
    }
    static var file: URL { dir.appendingPathComponent("config.json") }
    static var backup: URL { dir.appendingPathComponent("config.backup.json") }

    /// 读配置；第一次运行时按系统语言写一份「创作者」预设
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

    /// 只在内存里用某个预设（截图、演示时用），不碰配置文件
    static func preset(_ name: String) -> Loaded {
        if name == "personal" {
            return Loaded(config: personalDemo)
        }
        let lang = L.zh ? "zh" : "en"
        if let url = Bundle.main.url(forResource: "\(name).\(lang)", withExtension: "json", subdirectory: "presets"),
           let data = try? Data(contentsOf: url), let config = try? decode(data) {
            return Loaded(config: config)
        }
        return Loaded(config: builtIn)
    }

    /// 换成某个预设：原来的配置先备份到 config.backup.json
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

    static func save(_ config: AppConfig) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try JSONEncoder.pretty.encode(normalize(config))
        try data.write(to: file, options: .atomic)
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

    // MARK: -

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

    /// 补上空缺，去掉放不下的：最多保留 8 个 tab；至少保留 1 个启用；流水线、分段至少有一段
    private static func normalize(_ config: AppConfig) -> AppConfig {
        var c = config
        c.tabs = Array(c.tabs.prefix(8)).map { tab in
            var t = tab
            if t.type == .pipeline, (t.stages ?? []).isEmpty { t.stages = [ListSpec(title: t.title)] }
            if t.type == .sections, (t.sections ?? []).isEmpty { t.sections = [ListSpec(title: t.title)] }
            return t
        }
        if c.tabs.isEmpty { c.tabs = builtIn.tabs }
        if !c.tabs.contains(where: \.isEnabled) {
            c.tabs[0].enabled = nil
        }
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

    static let personalDemo = AppConfig(
        language: L.zh ? "zh" : "en",
        tabs: [
            TabSpec(
                type: .todo,
                title: "Todo",
                color: ThemeColorTone.pinkHex,
                list: L.s("待办", "To Do"),
                pinned: PinnedSpec(title: L.s("本月重点", "This Month"), file: "goals.md", heading: L.s("本月重点", "This Month"))
            ),
            TabSpec(
                type: .calendar,
                title: L.s("日程", "Calendar"),
                color: ThemeColorTone.violetHex,
                calendars: [L.s("日历", "Calendar")],
                dayPresets: [1, 3, 7, 30],
                days: 1
            ),
            TabSpec(
                type: .github,
                title: "PR & Issue",
                color: ThemeColorTone.cyanHex,
                scope: .account,
                repos: [
                    "Jianing1117/notchpad",
                ],
                includeForks: true,
                refreshInterval: 300,
                hideBots: false
            ),
            TabSpec(
                type: .pipeline,
                title: "Ideas",
                color: ThemeColorTone.greenHex,
                placeholder: L.s("新选题，回车保存", "New idea — press Return"),
                stages: [
                    ListSpec(title: L.s("选题", "Ideas"), list: L.s("选题", "Content Ideas")),
                    ListSpec(title: L.s("待拍", "Ready to Film"), list: L.s("待拍", "Ready to Film")),
                ],
                doneTitle: L.s("已拍", "Filmed"),
                showDone: false
            ),
            TabSpec(
                type: .done,
                title: "Done",
                color: ThemeColorTone.amberHex,
                days: 3
            ),
        ],
        obsidian: ObsidianSpec(vault: "~/Documents/DemoVault", diaryFolder: "日记", dateFormat: "YYYY_MM_DD", days: 1, dayPresets: [1, 3, 7], dayStart: "07:00")
    )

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
