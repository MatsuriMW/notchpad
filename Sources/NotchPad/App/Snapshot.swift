import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// `--snapshot <文件夹>`：把每个 tab、关键子视图与设置分段各存一张 PNG，然后退出。
/// 加 `--snapshot-transparent` 可输出透明底的刘海面板本体，方便后续合成海报或宣传图。
@MainActor
enum Snapshot {
    static func run(model: AppModel, to dir: URL) {
        let transparent = CommandLine.arguments.contains("--snapshot-transparent")
        let g = NotchGeometry.current(panel: model.config.panel)
        let canvas = transparent
            ? CGSize(width: g.size.width + NotchGeometry.margin * 2, height: g.size.height + NotchGeometry.margin)
            : CGSize(width: g.size.width + 200, height: g.size.height + 70)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        model.expanded = true
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            let lang = L.zh ? "zh" : "en"

            for (i, tab) in model.visibleTabs.enumerated() {
                model.showingSettings = false
                model.tabIndex = i
                if tab.type == .github { model.github.filter = .all }
                try? await Task.sleep(for: .milliseconds(300))
                let url = dir.appendingPathComponent("\(lang)-\(i + 1)-\(tab.type.rawValue).png")
                await capture(model: model, geometry: g, canvas: canvas, transparent: transparent, to: url)

                if model.demo && (tab.type == .calendar || tab.type == .done) {
                    let previousDays = tab.type == .calendar ? model.calendar.rangeDays : model.obsidian.diaryDays
                    for days in [7, 30] {
                        if tab.type == .calendar {
                            model.calendar.setRangeDaysSilently(days)
                            await model.calendar.reload(force: true)
                        } else {
                            model.obsidian.diaryDays = days
                        }
                        try? await Task.sleep(for: .milliseconds(250))
                        let prefix = "\(lang)-\(tab.type.rawValue)-\(days)d"
                        await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                                      to: dir.appendingPathComponent("\(prefix).png"))
                        model.search.open(scope: .currentTab)
                        model.search.queryText = L.s("评审", "review")
                        await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                                      to: dir.appendingPathComponent("\(prefix)-search.png"))
                        model.search.close()
                    }
                    if tab.type == .calendar {
                        model.calendar.setRangeDaysSilently(7)
                        model.calendar.agendaSource = .reminders
                        await model.calendar.reload(force: true)
                        try? await Task.sleep(for: .milliseconds(250))
                        await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                                      to: dir.appendingPathComponent("\(lang)-calendar-reminders-only.png"))
                        model.calendar.agendaSource = .all
                        model.calendar.setRangeDaysSilently(1)
                        model.fold.showOverdue = true
                        await model.calendar.reload(force: true)
                        try? await Task.sleep(for: .milliseconds(250))
                        await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                                      to: dir.appendingPathComponent("\(lang)-calendar-overdue-open.png"))
                        model.fold.showOverdue = false
                        model.calendar.rangeDays = previousDays
                    } else {
                        model.obsidian.diaryDays = previousDays
                    }
                }

                if tab.type == .github {
                    model.github.filter = .handledToday
                    try? await Task.sleep(for: .milliseconds(250))
                    let handledURL = dir.appendingPathComponent("\(lang)-\(i + 1)-github-handled.png")
                    await capture(model: model, geometry: g, canvas: canvas, transparent: transparent, to: handledURL)
                    model.github.filter = .all
                }

                if tab.type == .thread {
                    model.threadComposer.previewMode = true
                    try? await Task.sleep(for: .milliseconds(250))
                    await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                                  to: dir.appendingPathComponent("\(lang)-\(i + 1)-thread-preview.png"))
                    model.threadComposer.previewMode = false
                }

                if tab.type == .pipeline, model.demo, tab.boundFile == nil {
                    let originalConfig = model.config
                    var tempConfig = originalConfig
                    if let rawIdx = model.activeRawTabIndex() {
                        tempConfig.tabs[rawIdx].file = "Ideas.md"
                        model.setConfig(tempConfig)
                        if let resolved = tempConfig.tabs[rawIdx].resolvedPipelineFilePath(obsidian: tempConfig.obsidian) {
                            model.pipelineFiles.refresh(filePath: resolved, spec: tempConfig.tabs[rawIdx], force: true)
                        }
                        try? await Task.sleep(for: .milliseconds(300))
                        let fileURL = dir.appendingPathComponent("\(lang)-\(i + 1)-pipeline-file.png")
                        await capture(model: model, geometry: g, canvas: canvas, transparent: transparent, to: fileURL)

                        tempConfig.tabs[rawIdx].file = "PipelineTags.md"
                        tempConfig.tabs[rawIdx].pipelineMode = .tags
                        tempConfig.tabs[rawIdx].stageTagPrefix = "status"
                        tempConfig.tabs[rawIdx].omitFirstStageTag = true
                        tempConfig.tabs[rawIdx].excludedStageTags = ["archived"]
                        tempConfig.tabs[rawIdx].filterTags = ["#video", "#article"]
                        tempConfig.tabs[rawIdx].showDone = true
                        tempConfig.tabs[rawIdx].doneTitle = L.s("已发布", "Published")
                        tempConfig.tabs[rawIdx].stages = [
                            ListSpec(title: L.s("初稿", "Draft"), tag: "draft"),
                            ListSpec(title: L.s("制作中", "In Progress"), tag: "in-progress"),
                            ListSpec(title: L.s("已录制", "Recorded"), tag: "recorded"),
                        ]
                        model.setConfig(tempConfig)
                        if let resolved = tempConfig.tabs[rawIdx].resolvedPipelineFilePath(obsidian: tempConfig.obsidian) {
                            model.pipelineFiles.refresh(filePath: resolved, spec: tempConfig.tabs[rawIdx], force: true)
                        }
                        try? await Task.sleep(for: .milliseconds(300))
                        let tagsURL = dir.appendingPathComponent("\(lang)-\(i + 1)-pipeline-tags.png")
                        await capture(model: model, geometry: g, canvas: canvas, transparent: transparent, to: tagsURL)

                        tempConfig.tabs[rawIdx].file = "Plans/{{YYYY}}___{{MM}}.md"
                        tempConfig.tabs[rawIdx].pipelineMode = .checklist
                        tempConfig.tabs[rawIdx].filterTags = nil
                        tempConfig.tabs[rawIdx].showDone = true
                        tempConfig.tabs[rawIdx].doneTitle = L.s("已完成", "Done")
                        tempConfig.tabs[rawIdx].stages = [ListSpec(title: L.s("本月", "This Month"))]
                        model.setConfig(tempConfig)
                        if let resolved = model.resolvedPipelineFilePath(for: tempConfig.tabs[rawIdx]) {
                            model.pipelineFiles.refresh(
                                filePath: resolved,
                                spec: tempConfig.tabs[rawIdx],
                                month: model.resolvedPipelineMonth(for: tempConfig.tabs[rawIdx]),
                                boundary: model.diaryDayBoundary,
                                force: true
                            )
                        }
                        try? await Task.sleep(for: .milliseconds(300))
                        let monthlyURL = dir.appendingPathComponent("\(lang)-\(i + 1)-pipeline-monthly.png")
                        await capture(model: model, geometry: g, canvas: canvas, transparent: transparent, to: monthlyURL)
                        model.setConfig(originalConfig)
                    }
                }
            }

            model.showingSettings = false
            model.tabIndex = 0
            if let richTask = model.obsidian.todoTasks.first(where: { $0.rawTitle.contains("Theme.swift") }) {
                model.obsidian.beginEdit(richTask)
                try? await Task.sleep(for: .milliseconds(300))
                await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                              to: dir.appendingPathComponent("\(lang)-1-todo-editing.png"))
                model.obsidian.endEdit(save: false, source: model.diarySource, pins: model.pins)
                try? await Task.sleep(for: .milliseconds(150))
            }
            // Capture Todo with recursive outline children expanded (default collapsed sub-block + 1 expanded node)
            model.fold.expandedTaskChildren.insert("obs:/demo/2026_12_23.md|在 outline sidebar 里补上全局思维链")
            model.fold.expandedTaskChildren.insert("obs:/demo/2026_12_23.md|Add global thought map in outline sidebar")
            model.fold.expandedOutlineNodes.insert("obs:/demo/2026_12_23.md|在 outline sidebar 里补上全局思维链#0")
            model.fold.expandedOutlineNodes.insert("obs:/demo/2026_12_23.md|Add global thought map in outline sidebar#0")
            model.todoSortMode = .wikiLinkGroup
            try? await Task.sleep(for: .milliseconds(300))
            await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                          to: dir.appendingPathComponent("\(lang)-1-todo-grouped.png"))
            model.todoSortMode = .smart
            model.fold.expandedTaskChildren.removeAll()
            model.fold.expandedOutlineNodes.removeAll()

            // Capture Doing tab with an Agent Deck 🤖 record expanded showing nested turns
            if let doingIdx = model.visibleTabs.firstIndex(where: { $0.type == .doing }) {
                model.tabIndex = doingIdx
                model.fold.expandedTaskChildren.insert("obs:/demo/2026_12_23.md|notchpad -> Outline Tree & Notes Binding")
                model.fold.expandedOutlineNodes.insert("obs:/demo/2026_12_23.md|notchpad -> Outline Tree & Notes Binding#0")
                try? await Task.sleep(for: .milliseconds(300))
                await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                              to: dir.appendingPathComponent("\(lang)-\(doingIdx + 1)-doing-expanded.png"))
                model.fold.expandedTaskChildren.removeAll()
                model.fold.expandedOutlineNodes.removeAll()
            }

            // Capture Apple Notes fallback mode (no Obsidian configured)
            let savedConfig = model.config
            var notesOnlyConfig = savedConfig
            notesOnlyConfig.obsidian = nil
            notesOnlyConfig.notesDiary = AppleNotesDiarySpec(folder: "NotchPad", dateFormat: "YYYY-MM-DD", days: 3, dayPresets: [1, 3, 7], dayStart: "07:00")
            model.setConfig(notesOnlyConfig)
            model.obsidian.refresh(source: model.diarySource, force: true)
            model.tabIndex = 0
            try? await Task.sleep(for: .milliseconds(350))
            await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                          to: dir.appendingPathComponent("\(lang)-notes-mode-todo.png"))
            if let notesTask = model.obsidian.todoTasks.first {
                model.obsidian.beginEdit(notesTask)
                try? await Task.sleep(for: .milliseconds(250))
                await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                              to: dir.appendingPathComponent("\(lang)-notes-mode-editing.png"))
                model.obsidian.endEdit(save: false, source: model.diarySource, pins: model.pins)
            }
            if let doingIdx = model.visibleTabs.firstIndex(where: { $0.type == .doing }) {
                model.tabIndex = doingIdx
                try? await Task.sleep(for: .milliseconds(250))
                await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                              to: dir.appendingPathComponent("\(lang)-notes-mode-doing.png"))
            }
            model.tabIndex = 0
            model.showingSettings = true
            model.settingsSection = .capture
            try? await Task.sleep(for: .milliseconds(300))
            await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                          to: dir.appendingPathComponent("\(lang)-notes-mode-settings.png"))
            model.setConfig(savedConfig)
            model.obsidian.refresh(source: model.diarySource, force: true)
            model.showingSettings = false
            model.tabIndex = 0
            try? await Task.sleep(for: .milliseconds(250))

            model.search.open(scope: .currentTab)
            model.search.queryText = "Outline"
            try? await Task.sleep(for: .milliseconds(300))
            await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                          to: dir.appendingPathComponent("\(lang)-search-todo.png"))

            model.setSearchScope(.allTabs)
            try? await Task.sleep(for: .milliseconds(300))
            await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                          to: dir.appendingPathComponent("\(lang)-search-all.png"))
            model.search.close()

            model.showingSettings = true
            model.settingsSection = .modules
            try? await Task.sleep(for: .milliseconds(300))
            await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                          to: dir.appendingPathComponent("\(lang)-settings.png"))

            model.settingsSection = .capture
            try? await Task.sleep(for: .milliseconds(250))
            await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                          to: dir.appendingPathComponent("\(lang)-settings-capture.png"))

            model.settingsSection = .general
            try? await Task.sleep(for: .milliseconds(250))
            await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                          to: dir.appendingPathComponent("\(lang)-settings-general.png"))

            model.showingSettings = false
            model.tabIndex = 0
            model.recordingCue.setShield(true)
            model.recordingCue.start(
                RecordingCueItem(
                    id: "demo-cue",
                    title: L.s("演示快捷键与提词模式联动", "Demo hotkey and focus cue workflow"),
                    bullets: [
                        L.s("开场 15 秒展示悬停展开与收起", "Open with 15s hover expand/collapse demo"),
                        L.s("展示免打扰锁防穿帮效果", "Show recording shield preventing accidental popups"),
                        L.s("结尾汇总快捷键与自动化入口", "Wrap up with shortcuts and URL scheme triggers"),
                    ],
                    sourceFilePath: "/demo/PipelineTags.md",
                    lineIndex: 1,
                    expectedRawLine: "- Demo"
                ),
                spec: TabSpec(type: .pipeline, title: "Ideas", pipelineMode: .tags)
            )
            model.recordingCue.stepNext()
            try? await Task.sleep(for: .milliseconds(250))
            await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                          to: dir.appendingPathComponent("\(lang)-cue-strip.png"))
            model.recordingCue.stop()
            model.recordingCue.setShield(false)

            model.pendingMissingFile = MissingFilePrompt(
                targetPath: "~/Documents/DemoVault/Specs/new-note.md",
                displayLabel: "Specs/new-note.md",
                copyText: "Specs/new-note.md",
                isDirectory: false,
                sourceKind: .generic
            )
            try? await Task.sleep(for: .milliseconds(250))
            await capture(model: model, geometry: g, canvas: canvas, transparent: transparent,
                          to: dir.appendingPathComponent("\(lang)-missing-file-prompt.png"))
            model.pendingMissingFile = nil

            let originalConfig = model.config
            var smallConfig = originalConfig
            smallConfig.panel = PanelSpec(size: .small, width: nil, height: nil)
            model.setConfig(smallConfig)
            let smallG = NotchGeometry.current(panel: model.config.panel)
            let smallCanvas = transparent
                ? CGSize(width: smallG.size.width + NotchGeometry.margin * 2, height: smallG.size.height + NotchGeometry.margin)
                : CGSize(width: smallG.size.width + 200, height: smallG.size.height + 70)

            model.showingSettings = false
            model.tabIndex = 0
            try? await Task.sleep(for: .milliseconds(300))
            await capture(model: model, geometry: smallG, canvas: smallCanvas, transparent: transparent,
                          to: dir.appendingPathComponent("\(lang)-small-todo.png"))

            model.search.open(scope: .currentTab)
            model.search.queryText = "Outline"
            try? await Task.sleep(for: .milliseconds(300))
            await capture(model: model, geometry: smallG, canvas: smallCanvas, transparent: transparent,
                          to: dir.appendingPathComponent("\(lang)-small-search.png"))
            model.search.close()

            if model.demo, let index = model.visibleTabs.firstIndex(where: { $0.type == .calendar }) {
                model.tabIndex = index
                model.calendar.setRangeDaysSilently(365)
                await model.calendar.reload(force: true)
                await capture(model: model, geometry: smallG, canvas: smallCanvas, transparent: transparent,
                              to: dir.appendingPathComponent("\(lang)-small-calendar-365d.png"))
                model.tabIndex = 0
            }

            model.showingSettings = true
            model.settingsSection = .general
            try? await Task.sleep(for: .milliseconds(250))
            await capture(model: model, geometry: smallG, canvas: smallCanvas, transparent: transparent,
                          to: dir.appendingPathComponent("\(lang)-small-settings-general.png"))

            model.setConfig(originalConfig)

            NSApp.terminate(nil)
        }
    }

    private static func capture(
        model: AppModel,
        geometry g: NotchGeometry,
        canvas: CGSize,
        transparent: Bool,
        to url: URL
    ) async {
        let rootView: AnyView = transparent
            ? AnyView(NotchRootView(
                model: model,
                notch: g.notch,
                headerHeight: g.headerHeight,
                hasPhysicalNotch: g.hasPhysicalNotch,
                size: g.size,
                margin: NotchGeometry.margin
            )
                .frame(width: canvas.width, height: canvas.height, alignment: .top))
            : AnyView(Backdrop(model: model, geometry: g)
                .frame(width: canvas.width, height: canvas.height))

        let host = NSHostingView(rootView: rootView)
        host.frame = CGRect(origin: .zero, size: canvas)
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor

        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = !transparent
        window.backgroundColor = transparent ? .clear : .black
        window.hasShadow = false
        window.contentView = host
        window.appearance = NSAppearance(named: .darkAqua)
        host.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(300))

        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            if transparent, let ctx = NSGraphicsContext(bitmapImageRep: rep) {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = ctx
                ctx.cgContext.clear(host.bounds)
                NSGraphicsContext.restoreGraphicsState()
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            print(url.path)
        }
    }

    private struct Backdrop: View {
        @ObservedObject var model: AppModel
        let geometry: NotchGeometry

        var body: some View {
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.93, green: 0.90, blue: 0.95), Color(red: 0.76, green: 0.84, blue: 0.95)],
                               startPoint: .top, endPoint: .bottom)
                Rectangle().fill(Color.white.opacity(0.45)).frame(height: geometry.notch.height)
                NotchShape(top: 6, bottom: 10).fill(Color.black)
                    .frame(width: geometry.notch.width, height: geometry.notch.height)
                NotchRootView(
                    model: model,
                    notch: geometry.notch,
                    headerHeight: geometry.headerHeight,
                    hasPhysicalNotch: geometry.hasPhysicalNotch,
                    size: geometry.size,
                    margin: NotchGeometry.margin
                )
            }
        }
    }
}
