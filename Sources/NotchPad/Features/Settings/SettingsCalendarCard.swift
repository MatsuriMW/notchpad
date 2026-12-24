import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Settings card for selecting tracked macOS Calendar categories and default timeline range.
struct SettingsCalendarCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var calendar: CalendarState

    var body: some View {
        SettingsCard(title: L.s("日历追踪（时间轴 · 自然日）", "Calendar Tracking (Natural-Day Timeline)"), icon: "calendar") {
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
                        DayRangePicker(
                            presets: calTab.resolvedCalendarDayPresets,
                            selection: Binding(
                                get: { calTab.resolvedCalendarDays },
                                set: { model.setCalendarDefaultDays($0) }
                            ),
                            accent: Theme.violet,
                            model: model,
                            allowCustom: true,
                            customRange: DayRangePolicy.calendar.allowedRange
                        )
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
                                Task { await calendar.connect() }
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
                                    let c = Theme.accentColor(hex: cal.colorHex, fallback: Theme.violet)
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
}
