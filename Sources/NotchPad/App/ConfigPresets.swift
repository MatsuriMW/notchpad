import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Built-in non-destructive scene presets that only arrange and enable modules while preserving personal settings.
enum BuiltInScenePreset: String, CaseIterable, Identifiable {
    case workspace
    case focus
    case creator
    case minimal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .workspace: return L.s("全能工作台", "Workspace")
        case .focus: return L.s("专注执行", "Focus")
        case .creator: return L.s("创作者", "Creator")
        case .minimal: return L.s("极简", "Minimal")
        }
    }

    var summary: String {
        switch self {
        case .workspace: return L.s("Todo · Doing · 日程 · PR & Issue · Ideas · Done", "Todo · Doing · Calendar · GitHub · Ideas · Done")
        case .focus: return L.s("Todo · Doing · 日程 · Done", "Todo · Doing · Calendar · Done")
        case .creator: return L.s("选题 · 随手记 · Todo", "Ideas · Jots · Todo")
        case .minimal: return L.s("Todo · 随手记", "Todo · Jots")
        }
    }

    var tabKinds: [TabSpec.Kind] {
        switch self {
        case .workspace: return [.todo, .doing, .calendar, .github, .pipeline, .done]
        case .focus: return [.todo, .doing, .calendar, .done]
        case .creator: return [.pipeline, .jots, .sections]
        case .minimal: return [.todo, .jots]
        }
    }

    func matchesVisibleTabs(_ tabs: [TabSpec]) -> Bool {
        tabs.map(\.type) == tabKinds
    }
}

struct UserPreset: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var createdAt: Date
    var updatedAt: Date
    var config: AppConfig
}

struct ConfigSnapshot: Codable, Identifiable, Equatable {
    var id: String
    var createdAt: Date
    var reason: String
    var config: AppConfig
    var isLegacyBackup: Bool

    init(
        id: String,
        createdAt: Date,
        reason: String,
        config: AppConfig,
        isLegacyBackup: Bool = false
    ) {
        self.id = id
        self.createdAt = createdAt
        self.reason = reason
        self.config = config
        self.isLegacyBackup = isLegacyBackup
    }

    enum CodingKeys: String, CodingKey {
        case id, createdAt, reason, config, isLegacyBackup
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        reason = try c.decode(String.self, forKey: .reason)
        config = try c.decode(AppConfig.self, forKey: .config)
        isLegacyBackup = try c.decodeIfPresent(Bool.self, forKey: .isLegacyBackup) ?? false
    }
}

/// Pure config merging helpers for non-destructive preset switching and full user preset application.
enum ConfigPresetEngine {
    private static let maxTabs = TabBarScrollPolicy.maxTabs

    static func mergeBuiltInPreset(template: AppConfig, into current: AppConfig) -> AppConfig {
        // Layer 1: preserve personal environment & data-source configuration.
        var merged = AppConfig(
            language: current.language ?? template.language,
            hotkey: current.hotkey ?? template.hotkey,
            tabs: [],
            panel: current.panel ?? template.panel,
            obsidian: current.obsidian ?? template.obsidian,
            notesDiary: current.notesDiary ?? template.notesDiary
        )

        // Layer 2: enable and reorder matched existing tabs in place, keeping their bindings untouched.
        var unmatchedIndices = Array(current.tabs.indices)
        var activeTabs: [TabSpec] = []

        for tmplTab in template.tabs {
            if let poolPos = unmatchedIndices.firstIndex(where: { current.tabs[$0].type == tmplTab.type }) {
                let matchedIdx = unmatchedIndices.remove(at: poolPos)
                var tab = current.tabs[matchedIdx]
                tab.enabled = nil
                if tab.type == .pipeline && (tab.stages ?? []).isEmpty {
                    tab.stages = tmplTab.stages
                }
                if tab.type == .sections && (tab.sections ?? []).isEmpty {
                    tab.sections = tmplTab.sections
                }
                activeTabs.append(tab)
            } else {
                var tab = tmplTab
                tab.enabled = nil
                if tab.type == .todo, tab.pinned == nil,
                   let legacyPinned = unmatchedIndices
                    .map({ current.tabs[$0] })
                    .first(where: { $0.type == .sections && $0.pinned != nil })?.pinned {
                    tab.pinned = legacyPinned
                }
                activeTabs.append(tab)
            }
        }

        // Keep unmatched user tabs hidden instead of deleting their bindings.
        let hiddenTabs = unmatchedIndices.map { idx -> TabSpec in
            var tab = current.tabs[idx]
            tab.enabled = false
            return tab
        }

        if activeTabs.count + hiddenTabs.count <= maxTabs {
            merged.tabs = activeTabs + hiddenTabs
        } else {
            let remainingSlots = max(0, maxTabs - activeTabs.count)
            let prioritizedHidden = hiddenTabs.enumerated().sorted { lhs, rhs in
                let lb = hasPersonalBindings(lhs.element)
                let rb = hasPersonalBindings(rhs.element)
                if lb != rb { return lb }
                return lhs.offset < rhs.offset
            }
            let keptOffsets = Set(prioritizedHidden.prefix(remainingSlots).map(\.offset))
            let keptHidden = hiddenTabs.enumerated()
                .filter { keptOffsets.contains($0.offset) }
                .map(\.element)
            merged.tabs = Array(activeTabs.prefix(maxTabs)) + keptHidden
        }

        return ConfigStore.normalize(merged)
    }

    static func applyUserPreset(_ preset: UserPreset, onto current: AppConfig) -> AppConfig {
        var next = preset.config
        if next.language == nil {
            next.language = current.language
        }
        return ConfigStore.normalize(next)
    }

    static func visibleSummary(for config: AppConfig) -> String {
        config.visibleTabs.map(\.title).joined(separator: " · ")
    }

    private static func hasPersonalBindings(_ tab: TabSpec) -> Bool {
        if tab.boundFile != nil || tab.pinned != nil { return true }
        if !tab.resolvedCalendarSelectors.isEmpty { return true }
        if tab.scope == .account || !(tab.repos ?? []).isEmpty || !(tab.excludeRepos ?? []).isEmpty { return true }
        if let list = tab.list?.trimmingCharacters(in: .whitespacesAndNewlines), !list.isEmpty { return true }
        if let folder = tab.folder?.trimmingCharacters(in: .whitespacesAndNewlines), !folder.isEmpty { return true }
        if tab.days != nil || !(tab.dayPresets ?? []).isEmpty { return true }
        return false
    }
}

enum ConfigPresetError: Error, LocalizedError {
    case emptyName
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyName:
            return L.s("预设名称不能为空", "Preset name cannot be empty")
        case .writeFailed(let detail):
            return detail
        }
    }
}

/// Disk persistence for user-defined presets and rolling config snapshots (including legacy backup rescue).
enum ConfigPresetStore {
    static let maxSnapshots = 5

    static var presetsDir: URL {
        ConfigStore.dir.appendingPathComponent("presets", isDirectory: true)
    }

    static var snapshotsDir: URL {
        ConfigStore.dir.appendingPathComponent("snapshots", isDirectory: true)
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            let fmt = ISO8601DateFormatter()
            fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            try container.encode(fmt.string(from: date))
        }
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: raw) { return date }
            let plain = ISO8601DateFormatter()
            if let date = plain.date(from: raw) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date: \(raw)")
        }
        return d
    }

    // MARK: - User Presets

    static func listUserPresets() -> [UserPreset] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: presetsDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(UserPreset.self, from: data)
            }
            .sorted {
                if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    @discardableResult
    static func saveUserPreset(name: String, config: AppConfig, existingID: String? = nil) throws -> UserPreset {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ConfigPresetError.emptyName }
        let fm = FileManager.default
        try fm.createDirectory(at: presetsDir, withIntermediateDirectories: true)

        let now = Date()
        let resolvedID = existingID ?? UUID().uuidString.lowercased()
        let existing = existingID.flatMap { id in listUserPresets().first(where: { $0.id == id }) }
        let preset = UserPreset(
            id: resolvedID,
            name: trimmed,
            createdAt: existing?.createdAt ?? now,
            updatedAt: now,
            config: ConfigStore.normalize(config)
        )
        let data = try encoder.encode(preset)
        let url = presetFileURL(for: resolvedID)
        try data.write(to: url, options: .atomic)
        return preset
    }

    static func deleteUserPreset(id: String) throws {
        let fm = FileManager.default
        let url = presetFileURL(for: id)
        if fm.fileExists(atPath: url.path) {
            try fm.removeItem(at: url)
        }
    }

    // MARK: - Rolling Snapshots & Legacy Backup Rescue

    @discardableResult
    static func recordSnapshot(config: AppConfig, reason: String) throws -> ConfigSnapshot {
        let fm = FileManager.default
        try fm.createDirectory(at: snapshotsDir, withIntermediateDirectories: true)

        // Preserve any legacy single-slot config.backup.json before rolling snapshots are written.
        let existingFiles = snapshotFileURLs()
        if existingFiles.isEmpty, let legacy = loadLegacyBackupSnapshot() {
            let rescued = ConfigSnapshot(
                id: "legacy-\(legacyTimestampToken(legacy.createdAt))",
                createdAt: legacy.createdAt,
                reason: legacy.reason,
                config: legacy.config,
                isLegacyBackup: true
            )
            let legacyData = try encoder.encode(rescued)
            try legacyData.write(to: snapshotFileURL(for: rescued.id, createdAt: rescued.createdAt), options: .atomic)
        }

        let now = Date()
        let shortID = String(UUID().uuidString.prefix(8)).lowercased()
        let snapshot = ConfigSnapshot(
            id: "\(legacyTimestampToken(now))-\(shortID)",
            createdAt: now,
            reason: reason,
            config: ConfigStore.normalize(config),
            isLegacyBackup: false
        )
        let data = try encoder.encode(snapshot)
        try data.write(to: snapshotFileURL(for: snapshot.id, createdAt: now), options: .atomic)

        pruneOldSnapshots(keeping: maxSnapshots)
        return snapshot
    }

    static func listSnapshots() -> [ConfigSnapshot] {
        var loaded = snapshotFileURLs().compactMap { url -> ConfigSnapshot? in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? decoder.decode(ConfigSnapshot.self, from: data)
        }

        if let legacy = loadLegacyBackupSnapshot(),
           !loaded.contains(where: { $0.config == legacy.config }) {
            loaded.append(legacy)
        }

        return loaded.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id > $1.id
        }
    }

    static func restoreSnapshot(_ snapshot: ConfigSnapshot) -> AppConfig {
        ConfigStore.normalize(snapshot.config)
    }

    // MARK: - Helpers

    private static func presetFileURL(for id: String) -> URL {
        let safe = id.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return presetsDir.appendingPathComponent("\(safe).json")
    }

    private static func snapshotFileURL(for id: String, createdAt: Date) -> URL {
        let safe = id.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return snapshotsDir.appendingPathComponent("\(legacyTimestampToken(createdAt))-\(safe).json")
    }

    private static func snapshotFileURLs() -> [URL] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: snapshotsDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return urls.filter { $0.pathExtension == "json" }
    }

    private static func pruneOldSnapshots(keeping limit: Int) {
        let fm = FileManager.default
        let pairs: [(url: URL, createdAt: Date)] = snapshotFileURLs().compactMap { url in
            guard let data = try? Data(contentsOf: url),
                  let snap = try? decoder.decode(ConfigSnapshot.self, from: data)
            else { return nil }
            return (url, snap.createdAt)
        }.sorted { $0.createdAt > $1.createdAt }

        guard pairs.count > limit else { return }
        for entry in pairs.dropFirst(limit) {
            try? fm.removeItem(at: entry.url)
        }
    }

    private static func loadLegacyBackupSnapshot() -> ConfigSnapshot? {
        let backupURL = ConfigStore.backup
        guard FileManager.default.fileExists(atPath: backupURL.path),
              let data = try? Data(contentsOf: backupURL),
              let decoded = try? JSONDecoder().decode(AppConfig.self, from: data)
        else { return nil }
        let mtime = ((try? FileManager.default.attributesOfItem(atPath: backupURL.path))?[.modificationDate] as? Date) ?? Date()
        return ConfigSnapshot(
            id: "legacy-backup",
            createdAt: mtime,
            reason: L.s("旧版自动备份", "Legacy backup"),
            config: ConfigStore.normalize(decoded),
            isLegacyBackup: true
        )
    }

    private static func legacyTimestampToken(_ date: Date) -> String {
        String(Int64((date.timeIntervalSince1970 * 1000).rounded()))
    }
}
