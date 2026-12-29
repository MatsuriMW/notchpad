import XCTest
@testable import NotchPad

final class ConfigPresetsTests: XCTestCase {
    private func samplePersonalConfig() -> AppConfig {
        AppConfig(
            language: "zh",
            hotkey: "command+shift+space",
            tabs: [
                TabSpec(
                    type: .todo,
                    title: "我的待办",
                    color: "#5C86B4",
                    list: "核心清单",
                    pinned: PinnedSpec(title: "Q4", file: "~/vault/goals.md", heading: "Q4")
                ),
                TabSpec(type: .doing, title: "Doing", color: "#C8635F"),
                TabSpec(
                    type: .calendar,
                    title: "日程",
                    color: "#9E8EC9",
                    calendars: ["工作", "个人"],
                    dayPresets: [1, 7, 14],
                    days: 7
                ),
                TabSpec(
                    type: .github,
                    title: "代码",
                    color: "#6FB6CC",
                    scope: .account,
                    repos: ["acme/external"],
                    excludeRepos: ["acme/archive"],
                    includeForks: false,
                    hideBots: true
                ),
                TabSpec(
                    type: .pipeline,
                    title: "选题池",
                    color: "#68C28E",
                    file: "~/vault/Ideas.md",
                    stages: [ListSpec(title: "草稿"), ListSpec(title: "待发")],
                    doneTitle: "已发"
                ),
                TabSpec(type: .done, title: "Done", color: "#629C7F", days: 7),
            ],
            panel: PanelSpec(size: .small, width: nil, height: nil),
            obsidian: ObsidianSpec(vault: "~/vault", diaryFolder: "Diary", dateFormat: "YYYY-MM-DD", days: 3, dayPresets: [1, 3, 7], dayStart: "06:00"),
            notesDiary: AppleNotesDiarySpec(folder: "MyNotes", dateFormat: "YYYY-MM-DD", days: 2)
        )
    }

    func testMergeBuiltInPresetPreservesPersonalSettingsAndHidesUnmatchedTabs() {
        let current = samplePersonalConfig()
        let minimalTemplate = AppConfig(tabs: [
            TabSpec(type: .todo, title: "Todo", list: "默认"),
            TabSpec(type: .jots, title: "随手记", folder: "随手记"),
        ])

        let minimalMerged = ConfigPresetEngine.mergeBuiltInPreset(template: minimalTemplate, into: current)
        XCTAssertEqual(minimalMerged.language, "zh")
        XCTAssertEqual(minimalMerged.hotkey, "command+shift+space")
        XCTAssertEqual(minimalMerged.panel, PanelSpec(size: .small, width: nil, height: nil))
        XCTAssertEqual(minimalMerged.obsidian?.vault, "~/vault")
        XCTAssertEqual(minimalMerged.obsidian?.dayStart, "06:00")
        XCTAssertEqual(minimalMerged.notesDiary?.folder, "MyNotes")

        XCTAssertEqual(minimalMerged.visibleTabs.map(\.type), [.todo, .jots])
        XCTAssertEqual(minimalMerged.visibleTabs[0].list, "核心清单")
        XCTAssertEqual(minimalMerged.visibleTabs[0].pinned?.file, "~/vault/goals.md")
        XCTAssertEqual(minimalMerged.tabs.count, 7)

        let hiddenCalendar = minimalMerged.tabs.first { $0.type == .calendar }
        XCTAssertEqual(hiddenCalendar?.isEnabled, false)
        XCTAssertEqual(hiddenCalendar?.calendars, ["工作", "个人"])

        // Switching back to workspace restores every hidden tab with its original bindings intact.
        let workspaceTemplate = AppConfig(tabs: [
            TabSpec(type: .todo, title: "Todo"),
            TabSpec(type: .doing, title: "Doing"),
            TabSpec(type: .calendar, title: "Calendar", calendars: ["Default"]),
            TabSpec(type: .github, title: "GitHub", scope: .repos, repos: []),
            TabSpec(type: .pipeline, title: "Ideas", stages: [ListSpec(title: "Idea")]),
            TabSpec(type: .done, title: "Done"),
        ])
        let restored = ConfigPresetEngine.mergeBuiltInPreset(template: workspaceTemplate, into: minimalMerged)
        XCTAssertEqual(restored.visibleTabs.map(\.type), [.todo, .doing, .calendar, .github, .pipeline, .done])
        XCTAssertEqual(restored.visibleTabs[2].calendars, ["工作", "个人"])
        XCTAssertEqual(restored.visibleTabs[3].excludeRepos, ["acme/archive"])
        XCTAssertEqual(restored.visibleTabs[3].includeForks, false)
        XCTAssertEqual(restored.visibleTabs[4].file, "~/vault/Ideas.md")
        XCTAssertEqual(restored.tabs.first { $0.type == .jots }?.isEnabled, false)
    }

    func testMergeBuiltInPresetCapsAtEightTabsPrioritizingBoundHiddenTabs() {
        var current = samplePersonalConfig()
        current.tabs.append(TabSpec(type: .sections, title: "纯分段", enabled: false, sections: [ListSpec(title: "A")]))
        current.tabs.append(TabSpec(type: .jots, title: "绑定速记", enabled: false, folder: "重要速记"))

        let template = AppConfig(tabs: [
            TabSpec(type: .todo, title: "Todo"),
            TabSpec(type: .doing, title: "Doing"),
            TabSpec(type: .calendar, title: "Calendar"),
            TabSpec(type: .github, title: "GitHub"),
            TabSpec(type: .pipeline, title: "Ideas", stages: [ListSpec(title: "New")]),
            TabSpec(type: .done, title: "Done"),
            TabSpec(type: .sections, title: "ExtraSections", sections: [ListSpec(title: "S")]),
        ])
        // Current has 8 tabs; merging produces 7 active + 1 unmatched hidden bound jots tab -> 8 total.
        let merged = ConfigPresetEngine.mergeBuiltInPreset(template: template, into: current)
        XCTAssertEqual(merged.tabs.count, 8)
        XCTAssertEqual(merged.tabs.last?.type, .jots)
        XCTAssertEqual(merged.tabs.last?.folder, "重要速记")
        XCTAssertEqual(merged.tabs.last?.isEnabled, false)
    }

    func testUserPresetsCRUDAndRollingSnapshotsWithLegacyRescue() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("notchpad-presets-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let oldDir = getenv("NOTCHPAD_CONFIG_DIR").map { String(cString: $0) }
        setenv("NOTCHPAD_CONFIG_DIR", tmp.path, 1)
        defer {
            if let oldDir { setenv("NOTCHPAD_CONFIG_DIR", oldDir, 1) }
            else { unsetenv("NOTCHPAD_CONFIG_DIR") }
        }

        // Seed a legacy config.backup.json and verify it is surfaced and rescued on first snapshot.
        let legacyConfig = samplePersonalConfig()
        let backupData = try JSONEncoder.pretty.encode(legacyConfig)
        try backupData.write(to: ConfigStore.backup, options: .atomic)

        let discovered = ConfigPresetStore.listSnapshots()
        XCTAssertEqual(discovered.count, 1)
        XCTAssertTrue(discovered[0].isLegacyBackup)
        XCTAssertEqual(discovered[0].config.obsidian?.vault, "~/vault")

        // User presets CRUD
        let created = try ConfigPresetStore.saveUserPreset(name: "日常开发", config: legacyConfig)
        XCTAssertEqual(ConfigPresetStore.listUserPresets().map(\.name), ["日常开发"])
        XCTAssertThrowsError(try ConfigPresetStore.saveUserPreset(name: "   ", config: legacyConfig))

        var tweaked = legacyConfig
        tweaked.panel = PanelSpec(size: .large, width: nil, height: nil)
        let updated = try ConfigPresetStore.saveUserPreset(name: "日常开发", config: tweaked, existingID: created.id)
        XCTAssertEqual(updated.id, created.id)
        XCTAssertEqual(ConfigPresetStore.listUserPresets().count, 1)
        XCTAssertEqual(ConfigPresetStore.listUserPresets()[0].config.panel?.size, .large)

        // Rolling snapshots keep max 5 (rescued legacy + 7 new -> 5 newest files on disk)
        for i in 10...16 {
            var cfg = legacyConfig
            cfg.obsidian?.days = i
            try ConfigPresetStore.recordSnapshot(config: cfg, reason: "Snap \(i)")
            Thread.sleep(forTimeInterval: 0.005)
        }
        let snapshots = ConfigPresetStore.listSnapshots()
        let savedFiles = try FileManager.default.contentsOfDirectory(at: ConfigPresetStore.snapshotsDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        XCTAssertEqual(savedFiles.count, ConfigPresetStore.maxSnapshots)
        XCTAssertEqual(snapshots.first?.reason, "Snap 16")
        XCTAssertTrue(snapshots.contains(where: { $0.isLegacyBackup }))

        // Restore snapshot returns normalized config
        let restored = ConfigPresetStore.restoreSnapshot(snapshots[0])
        XCTAssertEqual(restored.obsidian?.days, 16)

        // Delete preset
        try ConfigPresetStore.deleteUserPreset(id: created.id)
        XCTAssertTrue(ConfigPresetStore.listUserPresets().isEmpty)
    }
}
