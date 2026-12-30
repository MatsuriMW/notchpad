import AppKit
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

enum ConfigStore {
    struct Loaded {
        var config: AppConfig
        /// 配置文件有问题时给用户看的一句话
        var notice: String?
    }

    static let presets = BuiltInScenePreset.allCases.map(\.rawValue)

    static func presetTitle(_ name: String) -> String {
        if let scene = BuiltInScenePreset(rawValue: name) {
            return "\(scene.title)：\(scene.summary)"
        }
        if name == "student" {
            return L.s("学生：作业 / 灵感 / Todo", "Student: Assignments / Ideas / Todo")
        }
        return name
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

    /// 补上空缺，去掉放不下的：最多保留 12 个 tab；至少保留 1 个启用；流水线、分段至少有一段
    static func normalize(_ config: AppConfig) -> AppConfig {
        var c = config
        c.tabs = Array(c.tabs.prefix(TabBarScrollPolicy.maxTabs)).map { tab in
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
                color: TaskKeywordPalette.todoHex,
                list: L.s("待办", "To Do"),
                pinned: PinnedSpec(title: L.s("本月重点", "This Month"), file: "goals.md", heading: L.s("本月重点", "This Month"))
            ),
            TabSpec(
                type: .doing,
                title: "Doing",
                color: TaskKeywordPalette.doingHex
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
                color: TaskKeywordPalette.doneHex,
                days: 3
            ),
            TabSpec(
                type: .thread,
                title: L.s("发送到X", "Post to X"),
                color: ThemeColorTone.cyanHex,
                xAccounts: [XAccountProfile(id: "demo-matsuri", name: L.s("马自立", "Matsuri"), handle: "Matsurimywaifu")],
                defaultXAccountID: "demo-matsuri",
                xAutoSplit: true,
                xLogToDiary: true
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
