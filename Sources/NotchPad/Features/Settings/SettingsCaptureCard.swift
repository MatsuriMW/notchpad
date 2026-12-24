import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Settings card for capture shortcuts legend and Obsidian diary settings.
struct SettingsCaptureCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let hasObsidian = model.config.obsidian != nil
        SettingsCard(
            title: hasObsidian ? L.s("录入与日记", "Capture & Diary") : L.s("录入与快捷键", "Capture & Shortcuts"),
            icon: "keyboard"
        ) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 12) {
                    if hasObsidian {
                        shortcutLegend(key: "⏎", label: L.s("记入今日 Obsidian 日记", "Save to today's Obsidian diary"), color: Theme.cyan)
                        shortcutLegend(key: "⌘⏎", label: L.s("记入 Apple 提醒事项", "Save to Apple Reminders"), color: Theme.pink)
                    } else {
                        shortcutLegend(key: "⏎", label: L.s("记入 Apple 提醒事项", "Save to Apple Reminders"), color: Theme.pink)
                        shortcutLegend(key: "⌘1–⌘N", label: L.s("切换模块", "Switch module"), color: Theme.cyan)
                    }
                }

                if let obs = model.config.obsidian {
                    Divider().overlay(Theme.hairline)
                    HStack(spacing: 8) {
                        Text(L.s("日记默认回溯天数", "Default diary lookback"))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.text.opacity(0.9))
                        Spacer()
                        DayRangePicker(
                            presets: obs.resolvedDayPresets,
                            selection: Binding(
                                get: { obs.resolvedDays },
                                set: { model.setObsidianDefaultDays($0) }
                            ),
                            accent: Theme.cyan,
                            model: model,
                            allowCustom: true,
                            customRange: DayRangePolicy.diary.allowedRange
                        )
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

    private func shortcutLegend(key: String, label: String, color: Color) -> some View {
        HStack(spacing: 6) {
            KeycapBadge(text: key, color: color, compact: true, tracking: 0.5)
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.dim)
                .lineLimit(1)
        }
    }
}
