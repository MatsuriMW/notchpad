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
    /// 未配置 Obsidian 时绑定的 macOS 备忘录按天笔记配置
    var notesDiary: AppleNotesDiarySpec?

    var resolvedHotKey: HotKeyShortcut.ConfigResolution {
        HotKeyShortcut.resolveConfig(hotkey)
    }

    var diarySource: DiarySourceConfig {
        if let obsidian {
            return .obsidian(obsidian)
        }
        return .appleNotes(notesDiary ?? AppleNotesDiarySpec())
    }

    var diaryDayBoundary: DayBoundary {
        switch diarySource {
        case .obsidian(let spec): return spec.resolvedDayBoundary
        case .appleNotes(let spec): return spec.resolvedDayBoundary
        }
    }

    var visibleTabs: [TabSpec] {
        let active = tabs.filter(\.isEnabled)
        if !active.isEmpty { return active }
        return tabs.first.map { [$0] } ?? []
    }
}

enum DiarySourceConfig: Equatable, Sendable {
    case obsidian(ObsidianSpec)
    case appleNotes(AppleNotesDiarySpec)

    var isObsidian: Bool {
        if case .obsidian = self { return true }
        return false
    }

    var obsidianSpec: ObsidianSpec? {
        if case .obsidian(let spec) = self { return spec }
        return nil
    }

    var notesSpec: AppleNotesDiarySpec? {
        if case .appleNotes(let spec) = self { return spec }
        return nil
    }

    var resolvedDays: Int {
        switch self {
        case .obsidian(let spec): return spec.resolvedDays
        case .appleNotes(let spec): return spec.resolvedDays
        }
    }

    var resolvedDayPresets: [Int] {
        switch self {
        case .obsidian(let spec): return spec.resolvedDayPresets
        case .appleNotes(let spec): return spec.resolvedDayPresets
        }
    }

    var resolvedDayBoundary: DayBoundary {
        switch self {
        case .obsidian(let spec): return spec.resolvedDayBoundary
        case .appleNotes(let spec): return spec.resolvedDayBoundary
        }
    }

    var resolvedDateFormat: String {
        switch self {
        case .obsidian(let spec): return spec.resolvedDateFormat
        case .appleNotes(let spec): return spec.resolvedDateFormat
        }
    }
}

struct AppleNotesDiarySpec: Codable, Equatable, Sendable {
    /// Apple 备忘录文件夹名（默认 "NotchPad"，避免切换中英语言拆出两套文件夹）
    var folder: String?
    /// 按天笔记标题日期格式，默认 "YYYY-MM-DD"
    var dateFormat: String?
    /// 默认抓取最近几天，默认 1（仅今天）
    var days: Int?
    /// 面板上可快速切换的天数档位，默认 [1, 3, 7]
    var dayPresets: [Int]?
    /// 自定义日记日切时间（如 "07:00"）；省略或 "00:00" 表示自然日
    var dayStart: String?

    var resolvedFolder: String {
        let trimmed = folder?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "NotchPad" : trimmed
    }
    var resolvedDateFormat: String {
        let trimmed = dateFormat?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "YYYY-MM-DD" : trimmed
    }
    var resolvedDays: Int { DayRangePolicy.diary.clamp(days ?? 1) }
    var resolvedDayPresets: [Int] { DayRangePolicy.diary.normalizePresets(dayPresets) }
    var resolvedDayBoundary: DayBoundary {
        guard let dayStart else { return .midnight }
        return DayBoundary(timeString: dayStart) ?? .midnight
    }
}

struct PanelSpec: Codable, Equatable {
    var size: PanelSizePreset?
    var width: Double?
    var height: Double?
}

struct ObsidianSpec: Codable, Equatable, Sendable {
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
        /// 进行中：Obsidian 最近 N 天日记的 DOING / NOW / IN-PROGRESS 及 Logseq active 关键词任务
        case doing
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
        /// X / Twitter 串推编排与发布（源自 Thread Studio）
        case thread
    }

    var type: Kind
    var title: String
    var enabled: Bool?
    var color: String?
    var placeholder: String?
    /// pipeline：可选绑定的 Markdown 文件路径（支持 /、~，或相对于 Obsidian Vault / 配置目录，支持 {{YYYY}}/{{MM}}/{{M}}）
    var file: String?
    /// pipeline：绑定文件不存在时自动写入的初始内容模板（支持 {{YYYY}}/{{MM}}/{{M}}）
    var newFileTemplate: String?
    /// pipeline
    var pipelineMode: PipelineMode?
    var stageTagPrefix: String?
    var omitFirstStageTag: Bool?
    var excludedStageTags: [String]?
    var filterTags: [String]?
    var defaultCaptureTags: [String]?
    var promoteFolder: String?
    var promoteTemplate: String?
    var stages: [ListSpec]?
    var doneTitle: String?
    var doneTag: String?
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
    /// thread（仅存元数据与偏好；API 密钥仅存 macOS 钥匙串）
    var xAccounts: [XAccountProfile]?
    var defaultXAccountID: String?
    var xPremiumLongPosts: Bool?
    var xAutoSplit: Bool?
    var xLogToDiary: Bool?
    var xPostTag: String?

    var isEnabled: Bool { enabled ?? true }
    var folderName: String { folder ?? title }

    var boundFile: String? {
        guard let raw = file?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return raw
    }

    var isMonthlyTemplate: Bool {
        boundFile.map(PipelineFilePathTemplate.isMonthlyTemplate) ?? false
    }

    func resolvedPipelineFilePath(
        obsidian: ObsidianSpec?,
        month: PipelineMonthPeriod? = nil,
        boundary: DayBoundary = .midnight
    ) -> String? {
        guard var raw = boundFile else { return nil }
        if PipelineFilePathTemplate.hasDateTokens(raw) {
            let period = month ?? PipelineMonthPeriod.current(boundary: boundary)
            raw = PipelineFilePathTemplate.resolve(raw, month: period)
        }
        if raw.hasPrefix("/") || raw.hasPrefix("~") {
            return NSString(string: raw).expandingTildeInPath
        }
        if let vault = obsidian?.resolvedVaultPath {
            return URL(fileURLWithPath: vault, isDirectory: true).appendingPathComponent(raw).path
        }
        return ConfigStore.dir.appendingPathComponent(raw).path
    }

    func resolvedNewFileContent(
        for month: PipelineMonthPeriod? = nil,
        boundary: DayBoundary = .midnight
    ) -> String? {
        guard let raw = newFileTemplate, !raw.isEmpty else { return nil }
        let period = month ?? PipelineMonthPeriod.current(boundary: boundary)
        return PipelineFilePathTemplate.resolve(raw, month: period)
    }

    var resolvedPipelineMode: PipelineMode { pipelineMode ?? .headings }

    var resolvedFilterTags: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in filterTags ?? [] {
            var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if !trimmed.hasPrefix("#") { trimmed = "#\(trimmed)" }
            if trimmed.count > 1, seen.insert(trimmed.lowercased()).inserted {
                out.append(trimmed)
            }
        }
        return out
    }

    var resolvedDefaultCaptureTags: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in defaultCaptureTags ?? [] {
            var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if !trimmed.hasPrefix("#") { trimmed = "#\(trimmed)" }
            if trimmed.count > 1, seen.insert(trimmed.lowercased()).inserted {
                out.append(trimmed)
            }
        }
        return out
    }

    var pipelineStages: [MarkdownPipelineStage] {
        (stages ?? []).map {
            MarkdownPipelineStage(
                title: $0.title,
                aliases: $0.listName == $0.title ? [] : [$0.listName],
                tag: $0.tag
            )
        }
    }

    var markdownPipelineConfig: MarkdownPipelineConfig {
        markdownPipelineConfig(for: nil)
    }

    func markdownPipelineConfig(
        for month: PipelineMonthPeriod?,
        boundary: DayBoundary = .midnight
    ) -> MarkdownPipelineConfig {
        let prefix = (stageTagPrefix?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "status"
        return MarkdownPipelineConfig(
            mode: resolvedPipelineMode,
            stages: pipelineStages,
            doneTitle: resolvedDoneTitle,
            tagOptions: TagPipelineOptions(
                stageTagPrefix: prefix,
                omitFirstStageTag: omitFirstStageTag ?? true,
                excludedStageTags: excludedStageTags ?? [],
                doneTag: doneTag
            ),
            defaultCaptureTags: resolvedDefaultCaptureTags,
            initialFileContent: resolvedNewFileContent(for: month, boundary: boundary)
        )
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
    /// tags 模式下的行内阶段标签名，不写就和 title 一样
    var tag: String?
    var color: String?

    var listName: String { list ?? title }
    var stageTagName: String {
        let trimmed = tag?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? title : trimmed
    }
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
