import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 内置设置面板：调整模块顺序与显示开关、Obsidian 默认天数与日切时间、日历追踪分类及通用偏好。
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var calendar: CalendarState

    init(model: AppModel) {
        self.model = model
        self.calendar = model.calendar
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.cyan)
                    Text(L.s("设置", "Settings"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.text)
                }
                Spacer()
                Button { model.showingSettings = false } label: {
                    Text(L.s("完成", "Done"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(Theme.text.opacity(0.92)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            ScrollView {
                VStack(spacing: 10) {
                    modulesCard
                    captureAndDiaryCard
                    calendarTrackingCard
                    generalCard
                }
                .padding(.bottom, 4)
            }
            .scrollIndicators(.never)
        }
        .onAppear {
            if model.calendarRawTabIndex != nil && calendar.state == .idle {
                Task { await calendar.attachChangeObserver { [weak model] in model?.calendarTabSpec } }
            }
        }
    }

    // MARK: - 卡片 1：模块顺序与显示

    private var modulesCard: some View {
        let tabs = model.config.tabs
        let enabledCount = tabs.filter(\.isEnabled).count

        return settingsCard(title: L.s("模块顺序与显示", "Modules & Order"), icon: "square.grid.2x2") {
            VStack(spacing: 5) {
                ForEach(Array(tabs.enumerated()), id: \.offset) { rawIndex, tab in
                    let tabColor = model.accent(for: tab, rawIndex: rawIndex)
                    let disableLocked = tab.isEnabled && !model.canDisableTab(at: rawIndex)

                    HStack(spacing: 8) {
                        Circle()
                            .fill(tab.isEnabled ? tabColor : Theme.faint)
                            .frame(width: 7, height: 7)

                        Text(tab.title)
                            .font(.system(size: 12.5, weight: tab.isEnabled ? .medium : .regular))
                            .foregroundStyle(tab.isEnabled ? Theme.text : Theme.dim)
                            .lineLimit(1)

                        Text(kindLabel(tab.type))
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(tab.isEnabled ? tabColor.opacity(0.9) : Theme.faint)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .fill((tab.isEnabled ? tabColor : Theme.faint).opacity(0.14)))

                        Text(tabSummary(tab))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.faint)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 4)

                        HStack(spacing: 2) {
                            moveButton(symbol: "chevron.up", disabled: rawIndex == 0) {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    model.moveTab(from: rawIndex, by: -1)
                                }
                            }
                            moveButton(symbol: "chevron.down", disabled: rawIndex == tabs.count - 1) {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    model.moveTab(from: rawIndex, by: 1)
                                }
                            }
                        }

                        Toggle("", isOn: Binding(
                            get: { tab.isEnabled },
                            set: { on in model.setTabEnabled(at: rawIndex, on) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .disabled(disableLocked)
                        .help(disableLocked
                            ? L.s("至少保留一个模块", "Keep at least one module enabled")
                            : (tab.isEnabled ? L.s("隐藏此模块", "Hide this module") : L.s("显示此模块", "Show this module")))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.black.opacity(tab.isEnabled ? 0.34 : 0.16))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Theme.hairline, lineWidth: 0.8)
                            )
                    )
                }

                if enabledCount <= 1 {
                    Text(L.s("至少保留一个模块处于启用状态。", "At least one module must remain enabled."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.amber)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                        .padding(.top, 2)
                }
            }
        }
    }

    // MARK: - 卡片 2：录入与日记

    private var captureAndDiaryCard: some View {
        settingsCard(title: L.s("录入与日记", "Capture & Diary"), icon: "keyboard") {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 12) {
                    shortcutLegend(key: "⏎", label: L.s("记入今日 Obsidian 日记", "Save to today's Obsidian diary"), color: Theme.cyan)
                    shortcutLegend(key: "⌘⏎", label: L.s("记入 Apple 提醒事项", "Save to Apple Reminders"), color: Theme.pink)
                }

                if let obs = model.config.obsidian {
                    Divider().overlay(Theme.hairline)
                    HStack(spacing: 8) {
                        Text(L.s("日记默认回溯天数", "Default diary lookback"))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.text.opacity(0.9))
                        Spacer()
                        HStack(spacing: 4) {
                            ForEach(obs.resolvedDayPresets, id: \.self) { days in
                                let on = obs.resolvedDays == days
                                Button { model.setObsidianDefaultDays(days) } label: {
                                    Text(days == 1 ? L.s("今天", "Today") : L.s("\(days)天", "\(days)d"))
                                        .font(.system(size: 10.5, weight: on ? .semibold : .regular))
                                        .foregroundStyle(on ? Color.black : Theme.dim)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2.5)
                                        .background(Capsule().fill(on ? Theme.cyan : Theme.field))
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Divider().overlay(Theme.hairline)
                    let boundary = obs.resolvedDayBoundary
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(L.s("日记日切时间", "Diary day boundary"))
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.text.opacity(0.9))
                            Spacer()
                            ForEach([0, 4, 6, 7], id: \.self) { h in
                                let preset = DayBoundary(hour: h)
                                let on = boundary == preset
                                Button { model.setObsidianDayStart(preset) } label: {
                                    Text(preset.formatted)
                                        .font(.system(size: 10, weight: on ? .semibold : .regular, design: .monospaced))
                                        .foregroundStyle(on ? Color.black : Theme.dim)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2.5)
                                        .background(Capsule().fill(on ? Theme.cyan : Theme.field))
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            HStack(spacing: 3) {
                                Button {
                                    model.setObsidianDayStart(DayBoundary(hour: max(0, boundary.hour - 1), minute: 0))
                                } label: {
                                    Image(systemName: "minus")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(boundary.hour <= 0 ? Theme.faint.opacity(0.45) : Theme.dim)
                                        .frame(width: 18, height: 18)
                                        .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(Theme.field))
                                }
                                .buttonStyle(.plain)
                                .disabled(boundary.hour <= 0)

                                Text(boundary.formatted)
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.cyan)
                                    .frame(width: 38)

                                Button {
                                    model.setObsidianDayStart(DayBoundary(hour: min(12, boundary.hour + 1), minute: 0))
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(boundary.hour >= 12 ? Theme.faint.opacity(0.45) : Theme.dim)
                                        .frame(width: 18, height: 18)
                                        .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(Theme.field))
                                }
                                .buttonStyle(.plain)
                                .disabled(boundary.hour >= 12)
                            }
                            .padding(.leading, 4)
                        }
                        Text(boundary.isCustom
                             ? L.s("每天 \(boundary.formatted) 前仍归入前一天的日记与 Done；日程时间轴仍按自然日。",
                                   "Before \(boundary.formatted), Diary & Done belong to the previous day. Calendar stays natural-day.")
                             : L.s("按自然日 00:00 切换日记与 Done。",
                                   "Diary & Done roll over at midnight (00:00)."))
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.faint)
                    }
                }
            }
        }
    }

    // MARK: - 卡片 3：日历追踪

    private var calendarTrackingCard: some View {
        settingsCard(title: L.s("日历追踪（时间轴 · 自然日）", "Calendar Tracking (Natural-Day Timeline)"), icon: "calendar") {
            if let rawIdx = model.calendarRawTabIndex {
                let calTab = model.config.tabs[rawIdx]
                let trackedIDs = Set(CalendarTimelineBuilder.filterCalendars(
                    calendar.availableCalendars,
                    selectedSelectors: calTab.resolvedCalendarSelectors
                ).map(\.id))

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(L.s("默认展示范围", "Default range"))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.text.opacity(0.9))
                        Spacer()
                        HStack(spacing: 4) {
                            ForEach(calTab.resolvedCalendarDayPresets, id: \.self) { days in
                                let on = calTab.resolvedCalendarDays == days
                                Button { model.setCalendarDefaultDays(days) } label: {
                                    Text(days == 1 ? L.s("今天", "Today") : L.s("\(days)天", "\(days)d"))
                                        .font(.system(size: 10.5, weight: on ? .semibold : .regular))
                                        .foregroundStyle(on ? Color.black : Theme.dim)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2.5)
                                        .background(Capsule().fill(on ? Theme.violet : Theme.field))
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Divider().overlay(Theme.hairline)

                    switch calendar.state {
                    case .denied:
                        HStack(spacing: 8) {
                            Text(L.s("尚未授权读取 macOS 日历。", "Calendar access is not granted yet."))
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.dim)
                            Spacer()
                            Button(L.s("打开系统设置", "Open Settings")) {
                                NSWorkspace.shared.open(SourceGate<EmptyView>.Pane.calendars.url)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.violet)
                        }
                    case .failed(let msg):
                        Text(L.s("读取日历出错：\(msg)", "Calendar error: \(msg)"))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.amber)
                    case .idle:
                        HStack(spacing: 8) {
                            Text(L.s("正在读取系统日历分类…", "Loading system calendars…"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.faint)
                            Spacer()
                            Button(L.s("授权并加载", "Authorize")) {
                                Task { await calendar.attachChangeObserver { [weak model] in model?.calendarTabSpec } }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.violet)
                        }
                    case .ready:
                        if calendar.availableCalendars.isEmpty {
                            Text(L.s("未发现可用日历分类。", "No calendars found."))
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.faint)
                        } else {
                            VStack(spacing: 4) {
                                ForEach(calendar.availableCalendars) { cal in
                                    let on = trackedIDs.contains(cal.id)
                                    let c = Color(hex: cal.colorHex) ?? Theme.violet
                                    HStack(spacing: 8) {
                                        Circle()
                                            .fill(c)
                                            .frame(width: 8, height: 8)
                                        Text(cal.title)
                                            .font(.system(size: 12, weight: on ? .medium : .regular))
                                            .foregroundStyle(on ? Theme.text : Theme.dim)
                                            .lineLimit(1)
                                        if !cal.accountTitle.isEmpty {
                                            Text(cal.accountTitle)
                                                .font(.system(size: 9.5))
                                                .foregroundStyle(Theme.faint)
                                                .lineLimit(1)
                                        }
                                        if cal.isSubscribed {
                                            Text(L.s("订阅", "Sub"))
                                                .font(.system(size: 9, weight: .medium))
                                                .foregroundStyle(Theme.faint)
                                                .padding(.horizontal, 4.5)
                                                .padding(.vertical, 1)
                                                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.field))
                                        }
                                        Spacer()
                                        Toggle("", isOn: Binding(
                                            get: { on },
                                            set: { _ in model.toggleTrackedCalendar(cal) }
                                        ))
                                        .labelsHidden()
                                        .toggleStyle(.switch)
                                        .controlSize(.mini)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(Color.black.opacity(on ? 0.34 : 0.14))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                    .strokeBorder(on ? c.opacity(0.32) : Theme.hairline, lineWidth: 0.7)
                                            )
                                    )
                                }
                            }
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Text(L.s("当前配置还没有「日程」模块。", "No Calendar module in config yet."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.dim)
                    Spacer()
                    Button {
                        model.addCalendarTab()
                    } label: {
                        Text(L.s("添加日程模块", "Add Calendar Tab"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(Theme.violet))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.config.tabs.count >= 8)
                }
            }
        }
    }

    // MARK: - 卡片 3：通用与高级配置

    private var generalCard: some View {
        settingsCard(title: L.s("通用与高级配置", "General & Advanced"), icon: "gearshape") {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    Text(L.s("界面语言", "Language"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.text.opacity(0.9))
                    Spacer()
                    languagePill(title: "中文", selected: L.zh) { model.setLanguage("zh") }
                    languagePill(title: "English", selected: !L.zh) { model.setLanguage("en") }
                }

                HStack(spacing: 10) {
                    Text(L.s("开机时启动", "Launch at Login"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.text.opacity(0.9))
                    Spacer()
                    Toggle("", isOn: Binding(get: { LoginItem.enabled }, set: { LoginItem.set($0) }))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }

                Divider().overlay(Theme.hairline)

                HStack(spacing: 8) {
                    Button { model.editConfig() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 10))
                            Text(L.s("编辑 config.json…", "Edit config.json…"))
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.text.opacity(0.88))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.field))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Menu {
                        ForEach(ConfigStore.presets, id: \.self) { name in
                            Button(ConfigStore.presetTitle(name)) { model.applyPreset(name) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 10))
                            Text(L.s("切换预设", "Switch Preset"))
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.dim)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.field))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()

                    Spacer()
                }
            }
        }
    }

    // MARK: - Helpers

    private func settingsCard<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5.5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.dim)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.dim)
            }
            content()
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Theme.field.opacity(0.8))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        )
    }

    private func moveButton(symbol: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(disabled ? Theme.faint.opacity(0.45) : Theme.dim)
                .frame(width: 20, height: 20)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.field))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func shortcutLegend(key: String, label: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(key)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color.opacity(0.14)))
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.dim)
                .lineLimit(1)
        }
    }

    private func languagePill(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.black : Theme.dim)
                .padding(.horizontal, 9)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(selected ? Theme.text.opacity(0.9) : Theme.field))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func kindLabel(_ kind: TabSpec.Kind) -> String {
        switch kind {
        case .todo: return "Todo"
        case .calendar: return L.s("日程", "Calendar")
        case .github: return "PR & Issue"
        case .pipeline: return L.s("流水线", "Pipeline")
        case .sections: return L.s("分段", "Sections")
        case .done: return "Done"
        case .jots: return L.s("速记", "Jots")
        }
    }

    private func tabSummary(_ tab: TabSpec) -> String {
        switch tab.type {
        case .calendar:
            let names = tab.resolvedCalendarSelectors
            return names.isEmpty ? L.s("未选分类", "No calendars") : names.joined(separator: "、")
        case .github:
            let n = tab.repos?.count ?? 0
            return L.s("\(n) 个仓库", "\(n) repos")
        case .todo:
            return tab.primaryTodoListName ?? L.s("Obsidian 日记", "Obsidian diary")
        case .pipeline:
            let n = tab.stages?.count ?? 0
            return L.s("\(n) 个阶段", "\(n) stages")
        case .sections:
            let n = tab.sections?.count ?? 0
            return L.s("\(n) 个分段", "\(n) sections")
        case .done:
            let d = tab.days ?? model.obsidian.diaryDays
            return L.s("最近 \(d) 天", "Last \(d)d")
        case .jots:
            return tab.folderName
        }
    }
}
