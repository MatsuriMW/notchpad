import AppKit
import ServiceManagement
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - 外形：从刘海里长出来的黑色面板

struct NotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + top, y: r.minY + top), control: CGPoint(x: r.minX + top, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + top, y: r.maxY - bottom))
        p.addQuadCurve(to: CGPoint(x: r.minX + top + bottom, y: r.maxY), control: CGPoint(x: r.minX + top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top - bottom, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - top, y: r.maxY - bottom), control: CGPoint(x: r.maxX - top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top, y: r.minY + top))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - top, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct NotchRootView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var cue: RecordingCueState
    let notch: CGSize
    let headerHeight: CGFloat
    let hasPhysicalNotch: Bool
    let size: CGSize
    let margin: CGFloat

    private let ear: CGFloat = 12

    init(
        model: AppModel,
        notch: CGSize,
        headerHeight: CGFloat,
        hasPhysicalNotch: Bool,
        size: CGSize,
        margin: CGFloat
    ) {
        self.model = model
        self.cue = model.recordingCue
        self.notch = notch
        self.headerHeight = headerHeight
        self.hasPhysicalNotch = hasPhysicalNotch
        self.size = size
        self.margin = margin
    }

    var body: some View {
        let open = model.expanded
        let isCueActive = cue.activeCue != nil
        let targetHeight = isCueActive ? min(size.height, 250) : size.height
        let shape = NotchShape(top: open ? ear : 6, bottom: open ? 24 : 10)

        ZStack(alignment: .top) {
            Color.black
            if open {
                Group {
                    if isCueActive {
                        RecordingCueView(
                            model: model,
                            cue: cue,
                            headerHeight: headerHeight,
                            hasPhysicalNotch: hasPhysicalNotch,
                            inset: ear
                        )
                    } else {
                        PanelContent(
                            model: model,
                            notch: notch,
                            headerHeight: headerHeight,
                            hasPhysicalNotch: hasPhysicalNotch,
                            panelWidth: size.width,
                            inset: ear
                        )
                    }
                }
                .frame(width: size.width, height: targetHeight)
                .scaleEffect(open ? 1.0 : 0.97, anchor: .top)
                .transition(.asymmetric(
                    insertion: .opacity.animation(.easeOut(duration: 0.09)),
                    removal: .opacity.animation(.easeIn(duration: 0.05))))
            }
        }
        .frame(width: open ? size.width : notch.width, height: open ? targetHeight : notch.height, alignment: .top)
        .clipShape(shape)
        .overlay(shape.stroke(Theme.hairline, lineWidth: 1).opacity(open ? 1 : 0))
        .shadow(color: .black.opacity(open ? 0.5 : 0), radius: 18, y: 8)
        .frame(width: size.width + margin * 2, height: size.height + margin, alignment: .top)
    }
}

// MARK: - 面板

struct PanelContent: View {
    @ObservedObject var model: AppModel
    let notch: CGSize
    let headerHeight: CGFloat
    let hasPhysicalNotch: Bool
    let panelWidth: CGFloat
    let inset: CGFloat

    var body: some View {
        let narrowHeader = hasPhysicalNotch && panelWidth < 680

        VStack(spacing: 0) {
            HStack(spacing: 0) {
                TabBar(model: model, narrow: narrowHeader).frame(maxWidth: .infinity, alignment: .leading)
                if hasPhysicalNotch {
                    Color.clear.frame(width: notch.width + (narrowHeader ? 8 : 12))
                } else {
                    Spacer(minLength: 16)
                }
                HeaderRight(model: model).frame(maxWidth: hasPhysicalNotch ? .infinity : nil, alignment: .trailing)
            }
            .padding(.horizontal, inset + (narrowHeader ? 10 : 14))
            .frame(height: headerHeight)

            if let notice = model.configNotice {
                Text(notice)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.amber)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, inset + 12)
                    .padding(.top, 6)
            }

            PanelBodyContainer(model: model, search: model.search, inset: inset)
        }
        .overlay {
            if let prompt = model.pendingMissingFile {
                MissingFilePromptOverlay(
                    prompt: prompt,
                    onConfirm: { model.confirmCreateMissingFile() },
                    onCopy: prompt.copyText != nil ? { model.copyPendingMissingFileText() } : nil,
                    onCancel: { model.cancelMissingFilePrompt() }
                )
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

/// Hosts the persistent GlobalSearchBar outside `.id(model.tabIndex)` so switching tabs keeps focus and query.
private struct PanelBodyContainer: View {
    @ObservedObject var model: AppModel
    @ObservedObject var search: SearchState
    let inset: CGFloat

    var body: some View {
        let i = min(model.tabIndex, max(0, model.visibleTabs.count - 1))
        let accent = model.accent(i)

        VStack(spacing: 8) {
            if !model.showingSettings && search.isPresented {
                GlobalSearchBar(
                    model: model,
                    search: search,
                    currentTabTitle: model.tab.title,
                    accent: accent,
                    hasMultipleTabs: model.visibleTabs.count > 1
                )
            }

            Group {
                if model.showingSettings {
                    SettingsView(model: model)
                } else if search.showsGlobalResults {
                    GlobalSearchResultsView(
                        model: model,
                        search: search,
                        obsidian: model.obsidian,
                        reminders: model.reminders,
                        calendar: model.calendar,
                        github: model.github,
                        notes: model.notes,
                        pipelineFiles: model.pipelineFiles,
                        pins: model.pins
                    )
                } else {
                    let tab = model.tab
                    switch tab.type {
                    case .todo: TodoTabView(model: model, search: search, spec: tab, index: i)
                    case .doing: DoingTabView(model: model, search: search, spec: tab, index: i)
                    case .calendar:
                        TimelineView(.everyMinute) { context in
                            CalendarTabView(model: model, calendar: model.calendar, search: search, spec: tab, index: i, now: context.date)
                        }
                    case .github: GitHubTabView(model: model, github: model.github, search: search, spec: tab, index: i)
                    case .pipeline: PipelineView(model: model, reminders: model.reminders, search: search, spec: tab, index: i)
                    case .sections: SectionsView(model: model, search: search, spec: tab, index: i)
                    case .done: DoneTabView(model: model, obsidian: model.obsidian, reminders: model.reminders, search: search, spec: tab, index: i)
                    case .jots: JotsView(model: model, notes: model.notes, search: search, spec: tab, index: i)
                    }
                }
            }
            .id(model.showingSettings ? -1 : (search.showsGlobalResults ? -2 : model.tabIndex))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, inset + 10)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct TabBar: View {
    @ObservedObject var model: AppModel
    let narrow: Bool

    var body: some View {
        let tabs = model.visibleTabs
        let compact = tabs.count >= 5 || narrow
        let spacing: CGFloat = (narrow && tabs.count >= 5) ? 7 : (compact ? 8.5 : 12)
        let fontSize: CGFloat = (narrow && tabs.count >= 5) ? 11 : (compact ? 11.5 : 12)

        ViewThatFits(in: .horizontal) {
            tabButtonsRow(tabs: tabs, spacing: spacing, fontSize: fontSize)
                .fixedSize(horizontal: true, vertical: false)

            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    tabButtonsRow(tabs: tabs, spacing: spacing, fontSize: fontSize)
                        .padding(.trailing, 18)
                }
                .scrollIndicators(.never)
                .overlay(alignment: .trailing) {
                    LinearGradient(
                        colors: [Color.black.opacity(0), Color.black],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 22)
                    .allowsHitTesting(false)
                }
                .onAppear {
                    proxy.scrollTo(model.tabIndex, anchor: .center)
                }
                .onChange(of: model.tabIndex) { _, idx in
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo(idx, anchor: .center)
                    }
                }
            }
        }
    }

    private func tabButtonsRow(tabs: [TabSpec], spacing: CGFloat, fontSize: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { i, tab in
                let on = !model.showingSettings && model.tabIndex == i
                Button {
                    model.selectTab(i)
                } label: {
                    HStack(spacing: 3.5) {
                        Text(tab.title)
                            .font(.system(size: fontSize, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? model.accent(i) : Theme.dim)
                            .lineLimit(1)
                            .fixedSize()
                        if tab.type == .github {
                            GitHubBadgeDot(github: model.github)
                        } else if tab.type == .calendar {
                            CalendarBadgeDot(calendar: model.calendar)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .id(i)
            }
        }
    }
}

/// 独立观察 GitHubState：后台轮询更新只重绘这颗 5×5 小点，不重绘整个 TabBar 或 PanelContent。
private struct GitHubBadgeDot: View {
    @ObservedObject var github: GitHubState

    var body: some View {
        if github.attentionCount > 0 {
            Circle()
                .fill(Theme.amber)
                .frame(width: 5, height: 5)
        }
    }
}

/// 独立观察 CalendarState：正在进行或 15 分钟内有日程时显示状态点。
private struct CalendarBadgeDot: View {
    @ObservedObject var calendar: CalendarState

    var body: some View {
        let summary = calendar.summary()
        if summary.needsAttentionDot {
            Circle()
                .fill(summary.ongoing != nil ? Theme.green : Theme.violet)
                .frame(width: 5, height: 5)
        }
    }
}

struct HeaderRight: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let now = Date()
        let boundary = model.diaryDayBoundary
        let logicalToday = boundary.logicalDay(for: now)
        let showDiaryBadge = boundary.isCustom && !Calendar.current.isDate(logicalToday, inSameDayAs: now)

        HStack(spacing: showDiaryBadge ? 7 : 10) {
            if showDiaryBadge {
                let source = model.diarySource
                let badgeColor = source.accentColor
                Text("\(source.shortSourceLabel) \(Fmt.shortMonthDay.string(from: logicalToday))")
                    .font(.system(size: 9.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(badgeColor.opacity(0.14)))
                    .lineLimit(1)
                    .fixedSize()
                    .help(source.isObsidian
                          ? L.s("当前处于 \(boundary.formatted) 日切线之前，日记、Doing 与 Done 仍归入上一天",
                                "Before \(boundary.formatted) cutoff — Diary, Doing, and Done still belong to the previous day")
                          : L.s("当前处于 \(boundary.formatted) 日切线之前，备忘录待办、Doing 与 Done 仍归入上一天",
                                "Before \(boundary.formatted) cutoff — Notes tasks, Doing, and Done still belong to the previous day"))
            }
            SearchHeaderButton(model: model, search: model.search)
            ShieldHeaderButton(cue: model.recordingCue)
            UpdateHeaderButton(model: model, updates: model.updates)
            let nextPreset = model.nextPanelSizePreset
            Button {
                model.togglePanelSize()
            } label: {
                Image(systemName: nextPreset == .small ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.dim)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(nextPreset == .small
                  ? L.s("切换为小尺寸（\(PanelSizePreset.small.dimensionsText)）", "Switch to Small (\(PanelSizePreset.small.dimensionsText))")
                  : L.s("切换为大尺寸（\(PanelSizePreset.large.dimensionsText)）", "Switch to Large (\(PanelSizePreset.large.dimensionsText))"))
            Button {
                model.endEdit(save: true)
                model.showingSettings.toggle()
            } label: {
                Image(systemName: model.showingSettings ? "gearshape.fill" : "gearshape")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(model.showingSettings ? Theme.cyan : Theme.dim)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L.s("设置", "Settings"))
            Menu {
                Button(L.s("设置…", "Settings…")) {
                    model.endEdit(save: true)
                    model.showingSettings = true
                }
                Button(L.s("刷新全部", "Refresh All")) { model.refreshAll() }
                Button(L.s("检查更新…", "Check for Updates…")) {
                    model.updates.checkNow(userInitiated: true)
                    model.showingSettings = true
                    model.settingsSection = .general
                }
                Button(L.s("编辑配置文件…", "Edit Config…")) { model.editConfig() }
                Menu(L.s("场景预设（保留个人设置）", "Scene Presets (Keep Settings)")) {
                    ForEach(BuiltInScenePreset.allCases) { preset in
                        Button(preset.title) { model.applyBuiltInPreset(preset) }
                    }
                    if !model.userPresets.isEmpty {
                        Divider()
                        ForEach(model.userPresets) { preset in
                            Button(preset.name) { model.applyUserPreset(preset) }
                        }
                    }
                    if let latest = model.configSnapshots.first {
                        Divider()
                        Button(L.s("恢复上次配置（\(latest.reason)）", "Restore Last Config (\(latest.reason))")) {
                            model.restoreConfigSnapshot(latest)
                        }
                    }
                    Divider()
                    Button(L.s("管理预设…", "Manage Presets…")) {
                        model.endEdit(save: true)
                        model.showingSettings = true
                        model.settingsSection = .general
                    }
                }
                Menu(L.s("界面语言", "Language")) {
                    Toggle("中文", isOn: Binding(get: { L.zh }, set: { if $0 { model.setLanguage("zh") } }))
                    Toggle("English", isOn: Binding(get: { !L.zh }, set: { if $0 { model.setLanguage("en") } }))
                }
                Divider()
                Toggle(L.s("时间提示", "Time hints"), isOn: $model.showTimeHints)
                Toggle(
                    L.s("演示/录制免打扰锁", "Recording Shield"),
                    isOn: Binding(
                        get: { model.recordingCue.shieldEnabled },
                        set: { model.recordingCue.setShield($0) }
                    )
                )
                Toggle(L.s("开机时启动", "Launch at Login"), isOn: Binding(get: { LoginItem.enabled }, set: { LoginItem.set($0) }))
                Divider()
                Button(L.s("退出刘海记", "Quit NotchPad")) { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.dim)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }
}

/// 独立观察 RecordingCueState：切换免打扰锁只重绘顶部图标按钮。
private struct ShieldHeaderButton: View {
    @ObservedObject var cue: RecordingCueState

    var body: some View {
        Button {
            cue.toggleShield()
        } label: {
            Image(systemName: cue.shieldEnabled ? "eye.slash.fill" : "eye.slash")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(cue.shieldEnabled ? Theme.amber : Theme.dim)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(cue.shieldEnabled
              ? L.s("演示/录制免打扰锁已开启（点击关闭）", "Recording Shield enabled (click to disable)")
              : L.s("开启演示/录制免打扰锁（禁用悬停展开）", "Enable Recording Shield (blocks hover expand)"))
    }
}

/// 独立观察 SearchState：展开/收起搜索框只重绘搜索图标按钮。
private struct SearchHeaderButton: View {
    let model: AppModel
    @ObservedObject var search: SearchState

    var body: some View {
        Button {
            model.toggleGlobalSearch()
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(search.isPresented ? Theme.cyan : Theme.dim)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L.s("搜索 (⌘F)", "Search (⌘F)"))
    }
}

enum LoginItem {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("NotchPad: login item failed \(error)")
        }
    }
}
