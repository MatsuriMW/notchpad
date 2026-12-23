import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - Done Tab：汇总 Obsidian 非 AI DONE + Apple 提醒事项近期完成

struct DoneTabView: View {
    let model: AppModel
    @ObservedObject var obsidian: ObsidianState
    @ObservedObject var reminders: RemindersState
    let spec: TabSpec
    let index: Int

    var body: some View {
        let accent = model.accent(index)
        let doneItems = model.unifiedDoneItems(days: obsidian.diaryDays)
        let obsCount = doneItems.filter { if case .obsidian = $0 { return true }; return false }.count
        let remCount = doneItems.count - obsCount
        let groups = Dictionary(grouping: doneItems, by: \.day).sorted { $0.key > $1.key }

        VStack(spacing: 8) {
            HStack(spacing: 8) {
                DayRangePicker(presets: model.dayPresets, selection: $obsidian.diaryDays, accent: accent)
                Spacer()
                Text(L.s("Obsidian \(obsCount) · 提醒事项 \(remCount)", "Obsidian \(obsCount) · Reminders \(remCount)"))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 4)

            if doneItems.isEmpty {
                Hint(text: L.s("最近 \(obsidian.diaryDays) 天还没有已完成的非 AI 任务。",
                               "No completed manual tasks in the last \(obsidian.diaryDays) day(s)."))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(groups, id: \.key) { day, items in
                            Text(Fmt.dayLabel(day))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(Theme.faint)
                                .padding(.horizontal, 10)
                                .padding(.top, 10)
                                .padding(.bottom, 3)

                            ForEach(items) { entry in
                                doneRow(entry)
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }

    @ViewBuilder
    private func doneRow(_ entry: UnifiedDoneItem) -> some View {
        switch entry {
        case .obsidian(let task):
            DoneItemRow(
                title: task.title,
                badge: L.s("日记", "Diary"),
                badgeColor: Theme.cyan,
                onUndo: { obsidian.toggle(task, spec: model.config.obsidian) },
                onOpen: { obsidian.open(task, demo: model.demo, collapse: model.collapse) }
            )
        case .reminder(let item, let sourceLabel, let color):
            DoneItemRow(
                title: item.title,
                badge: sourceLabel,
                badgeColor: color,
                onUndo: { reminders.toggle(item) },
                onOpen: nil
            )
        }
    }
}

struct DoneItemRow: View {
    let title: String
    let badge: String
    let badgeColor: Color
    let onUndo: () -> Void
    let onOpen: (() -> Void)?

    @State private var hover = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: onUndo) {
                ZStack {
                    Circle().strokeBorder(Theme.faint, lineWidth: 1.3)
                    Image(systemName: "checkmark")
                        .font(.system(size: 7, weight: .black))
                        .foregroundStyle(Theme.dim)
                }
                .frame(width: 14, height: 14)
                .frame(width: 20, height: 18)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L.s("点一下恢复为未完成", "Click to undo"))

            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Theme.dim)
                .strikethrough(true, color: Theme.faint)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 1)
                .contentShape(Rectangle())
                .onTapGesture { onOpen?() }

            Text(badge)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(badgeColor.opacity(0.85))
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(badgeColor.opacity(0.12)))
                .padding(.top, 2)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hover ? Theme.hover : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}
