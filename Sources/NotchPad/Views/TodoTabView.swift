import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - Todo Tab：Obsidian 最近 N 天非 AI 任务 + Apple 提醒事项分段

struct TodoTabView: View {
    let model: AppModel
    let spec: TabSpec
    let index: Int

    private var sections: [ListSpec] { spec.sections ?? [] }

    var body: some View {
        let accent = model.accent(index)
        let hasObsidian = model.config.obsidian != nil

        VStack(spacing: 8) {
            if let pinned = spec.pinned {
                PinnedCard(model: model, spec: pinned, state: model.pinned[index])
            }
            if !sections.isEmpty {
                RemindersQuickInput(
                    model: model,
                    reminders: model.reminders,
                    spec: spec,
                    index: index,
                    showRemindersLabel: hasObsidian
                )
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if hasObsidian {
                        ObsidianDiarySection(model: model, obsidian: model.obsidian, accent: accent)
                    }
                    if !sections.isEmpty {
                        if hasObsidian {
                            Divider().overlay(Theme.hairline).padding(.vertical, 6).padding(.horizontal, 8)
                        }
                        RemindersSectionsList(
                            model: model,
                            reminders: model.reminders,
                            spec: spec,
                            index: index,
                            showDoneItems: false,
                            hasHeaderAbove: hasObsidian
                        )
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }
}

/// 独立观察 ObsidianState：与提醒事项区域互不触发重绘。
private struct ObsidianDiarySection: View {
    let model: AppModel
    @ObservedObject var obsidian: ObsidianState
    let accent: Color

    var body: some View {
        let openTasks = obsidian.openTasks
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(L.s("Obsidian 日记", "Obsidian Diary"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.cyan)
                if !openTasks.isEmpty {
                    Text("\(openTasks.count)")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.faint)
                }
            }
            Spacer()
            DayRangePicker(presets: model.dayPresets, selection: $obsidian.diaryDays, accent: Theme.cyan)
            Button { obsidian.refresh(spec: model.config.obsidian, force: true) } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.dim)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L.s("重读日记", "Reload diary notes"))
        }
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .padding(.bottom, 4)

        if let err = obsidian.writeNotice {
            Text(err)
                .font(.system(size: 11))
                .foregroundStyle(Theme.amber)
                .padding(.horizontal, 10)
                .padding(.bottom, 3)
        }

        switch obsidian.state {
        case .failed(let message):
            EmptyLine(text: message)
        case .idle:
            EmptyLine(text: L.s("正在读取日记…", "Reading daily notes…"))
        default:
            if openTasks.isEmpty {
                EmptyLine(text: L.s("这几天日记里没有未完成的手写任务", "No open manual tasks in recent diary notes"))
            } else {
                ForEach(openTasks) { task in
                    ObsidianTaskRow(
                        task: task,
                        accent: accent,
                        showDay: obsidian.diaryDays > 1,
                        onToggle: { obsidian.toggle(task, spec: model.config.obsidian) },
                        onOpen: { obsidian.open(task, demo: model.demo, collapse: model.collapse) }
                    )
                }
            }
        }
    }
}

// MARK: - 原有纯提醒事项分段清单（向后兼容，复用 RemindersSectionsList）

struct SectionsView: View {
    let model: AppModel
    let spec: TabSpec
    let index: Int

    private var sections: [ListSpec] { spec.sections ?? [] }

    var body: some View {
        VStack(spacing: 8) {
            if let pinned = spec.pinned {
                PinnedCard(model: model, spec: pinned, state: model.pinned[index])
            }
            if !sections.isEmpty {
                RemindersQuickInput(
                    model: model,
                    reminders: model.reminders,
                    spec: spec,
                    index: index,
                    showRemindersLabel: false
                )
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    RemindersSectionsList(
                        model: model,
                        reminders: model.reminders,
                        spec: spec,
                        index: index,
                        showDoneItems: true,
                        hasHeaderAbove: false
                    )
                }
            }
            .scrollIndicators(.never)
        }
    }
}
