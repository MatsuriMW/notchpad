import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - Todo Tab：统一单列表（去四象限），Obsidian 日记任务 + Apple 提醒事项合流，置顶 → A → B → C → 普通

struct TodoTabView: View {
    let model: AppModel
    @ObservedObject var search: SearchState
    let spec: TabSpec
    let index: Int

    var body: some View {
        let accent = model.accent(index)
        let hasObsidian = model.config.obsidian != nil

        VStack(spacing: 8) {
            if let pinned = spec.pinned {
                PinnedCard(model: model, spec: pinned, state: model.pinned[index], query: search.activeQuery)
            }
            if hasObsidian || spec.primaryTodoListName != nil {
                QuickCaptureBar(
                    model: model,
                    placeholder: resolvedPlaceholder(hasObsidian: hasObsidian, targetList: spec.primaryTodoListName),
                    dotColor: hasObsidian ? Theme.cyan : accent,
                    showPriority: true,
                    focusTick: model.todoFocusTick,
                    consumeAutoFocus: { model.consumePendingTodoFocus() },
                    primaryPillLabel: hasObsidian ? L.s("⏎ 日记", "⏎ Diary") : L.s("⏎ 提醒", "⏎ Rem"),
                    primaryPillColor: hasObsidian ? Theme.cyan : Theme.pink,
                    secondaryPillLabel: (hasObsidian && spec.primaryTodoListName != nil) ? L.s("⌘⏎ 提醒", "⌘⏎ Rem") : nil,
                    secondaryPillColor: Theme.pink,
                    onPrimarySubmit: { text, priority, showFeedback in
                        if hasObsidian {
                            model.obsidian.append(text, priority: priority, spec: model.config.obsidian) {
                                showFeedback(L.s("已记入今日日记", "Saved to today's diary"), Theme.cyan)
                            }
                        } else if let targetList = spec.primaryTodoListName {
                            model.reminders.add(text, list: targetList, priority: priority)
                            showFeedback(L.s("已记入提醒事项", "Saved to Reminders"), Theme.pink)
                        }
                    },
                    onSecondarySubmit: spec.primaryTodoListName != nil ? { text, priority, showFeedback in
                        guard let targetList = spec.primaryTodoListName else {
                            showFeedback(L.s("未配置提醒事项列表", "No Reminders list configured"), Theme.amber)
                            return
                        }
                        model.reminders.add(text, list: targetList, priority: priority)
                        showFeedback(L.s("已记入提醒事项", "Saved to Reminders"), Theme.pink)
                    } : nil
                )
            }
            UnifiedTodoList(
                model: model,
                obsidian: model.obsidian,
                reminders: model.reminders,
                pins: model.pins,
                search: search,
                spec: spec,
                accent: accent,
                hasObsidian: hasObsidian
            )
        }
    }

    private func resolvedPlaceholder(hasObsidian: Bool, targetList: String?) -> String {
        if let placeholder = spec.placeholder { return placeholder }
        if hasObsidian && targetList != nil {
            return L.s("写一条待办 · ⏎ 记入日记 · ⌘⏎ 提醒事项", "New to-do · ⏎ Diary · ⌘⏎ Reminders")
        }
        if hasObsidian {
            return L.s("写一条待办到今日日记，回车保存", "Add to today's diary — press Return")
        }
        return L.s("写一条待办到提醒事项，回车保存", "Add a reminder — press Return")
    }
}

private struct UnifiedTodoList: View {
    let model: AppModel
    @ObservedObject var obsidian: ObsidianState
    @ObservedObject var reminders: RemindersState
    @ObservedObject var pins: PinState
    @ObservedObject var search: SearchState
    let spec: TabSpec
    let accent: Color
    let hasObsidian: Bool

    private var listNames: [String] { spec.todoListNames }

    private func isFocused(_ entry: UnifiedTodoItem) -> Bool {
        pins.isPinned(entry.pinKey) || entry.priority != nil
    }

    var body: some View {
        let query = search.activeQuery
        let allItems = model.unifiedTodoItems(for: spec)
        let items = query.isEmpty ? allItems : allItems.filter { SearchMatcher.matches(todo: $0, query: query) }
        let focusedCount = items.filter(isFocused).count
        let showReminderInlineError = hasObsidian && !listNames.isEmpty && (reminders.state == .denied || isFailed(reminders.state))

        VStack(spacing: 6) {
            HStack(spacing: 8) {
                if !query.isEmpty {
                    Text(L.s("命中 \(items.count) / 共 \(allItems.count)", "\(items.count) / \(allItems.count) matched"))
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.dim)
                } else if focusedCount > 0 {
                    Text(L.s("置顶/优先 \(focusedCount) · 共 \(items.count)", "\(focusedCount) focused · \(items.count) total"))
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.dim)
                } else {
                    Text(L.s("共 \(items.count) 条", "\(items.count) open"))
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.faint)
                }
                Spacer()
                if hasObsidian {
                    DayRangePicker(
                        presets: model.dayPresets,
                        selection: $obsidian.diaryDays,
                        accent: Theme.cyan,
                        model: model,
                        allowCustom: true,
                        customRange: DayRangePolicy.diary.allowedRange
                    )
                }
                Button {
                    obsidian.refresh(spec: model.config.obsidian, force: true)
                    Task { await reminders.reload() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.dim)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("刷新待办", "Refresh todos"))
            }
            .padding(.horizontal, 6)

            if let err = obsidian.writeNotice {
                InlineNoticeBanner(text: err)
            }

            if showReminderInlineError {
                inlineRemindersBanner
            }

            if !hasObsidian && !listNames.isEmpty {
                SourceGate(state: reminders.state, what: L.s("提醒事项", "Reminders"), pane: .reminders) {
                    listContent(items: items, focusedCount: focusedCount)
                }
            } else {
                listContent(items: items, focusedCount: focusedCount)
            }
        }
    }

    @ViewBuilder
    private var inlineRemindersBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(Theme.amber)
            if case .failed(let msg) = reminders.state {
                Text(L.s("提醒事项读取出错：\(msg)", "Reminders error: \(msg)"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
            } else {
                Text(L.s("提醒事项未授权，当前仅显示 Obsidian 日记。", "Reminders access off — showing Obsidian only."))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.dim)
                Spacer()
                Button(L.s("去设置", "Settings")) {
                    NSWorkspace.shared.open(SourceGate<EmptyView>.Pane.reminders.url)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.cyan)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.amber.opacity(0.08)))
    }

    @ViewBuilder
    private func listContent(items: [UnifiedTodoItem], focusedCount: Int) -> some View {
        if items.isEmpty {
            if search.isActive {
                SearchEmptyState(model: model, search: search, accent: accent)
            } else if hasObsidian, case .failed(let msg) = obsidian.state {
                EmptyLine(text: msg)
            } else if (hasObsidian && obsidian.state == .idle) || (!listNames.isEmpty && reminders.state == .idle) {
                EmptyLine(text: L.s("正在读取待办…", "Loading tasks…"))
            } else {
                EmptyLine(text: L.s("暂无未完成待办", "No open tasks"))
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, entry in
                        if idx == focusedCount && focusedCount > 0 {
                            Divider()
                                .overlay(Theme.hairline)
                                .padding(.vertical, 5)
                                .padding(.horizontal, 8)
                        }
                        UnifiedTodoRow(
                            model: model,
                            entry: entry,
                            obsidian: obsidian,
                            reminders: reminders,
                            pins: pins,
                            isPinned: pins.isPinned(entry.pinKey),
                            accent: accent,
                            showObsidianDay: obsidian.diaryDays > 1,
                            onToggleDone: { toggleDone(entry) },
                            onTogglePin: { pins.toggle(entry.pinKey) },
                            onSetPriority: { p in setPriority(entry, to: p) },
                            onBeginEdit: { beginEdit(entry) },
                            onOpenSource: openSourceAction(entry),
                            onOpenWikiLink: { link in
                                obsidian.openWikiLink(link, spec: model.config.obsidian, demo: model.demo, collapse: model.collapse)
                            },
                            onDelete: { includeChildren, onConfirm in
                                deleteEntry(entry, includeChildren: includeChildren, onNeedsChildrenConfirm: onConfirm)
                            }
                        )
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    private func toggleDone(_ entry: UnifiedTodoItem) {
        switch entry {
        case .obsidian(let task):
            obsidian.toggle(task, spec: model.config.obsidian)
        case .reminder(let item):
            reminders.toggle(item)
        }
    }

    private func setPriority(_ entry: UnifiedTodoItem, to priority: TaskPriority?) {
        switch entry {
        case .obsidian(let task):
            obsidian.setPriority(task, to: priority, spec: model.config.obsidian)
        case .reminder(let item):
            reminders.setPriority(item, to: priority)
        }
    }

    private func beginEdit(_ entry: UnifiedTodoItem) {
        switch entry {
        case .obsidian(let task):
            obsidian.beginEdit(task)
        case .reminder(let item):
            reminders.beginEdit(item)
        }
    }

    private func openSourceAction(_ entry: UnifiedTodoItem) -> (() -> Void)? {
        guard case .obsidian(let task) = entry else { return nil }
        return { obsidian.open(task, demo: model.demo, collapse: model.collapse) }
    }

    private func deleteEntry(_ entry: UnifiedTodoItem, includeChildren: Bool, onNeedsChildrenConfirm: ((Int) -> Void)?) {
        switch entry {
        case .obsidian(let task):
            obsidian.delete(task, includeChildren: includeChildren, spec: model.config.obsidian, pins: pins, onNeedsChildrenConfirm: onNeedsChildrenConfirm)
        case .reminder(let item):
            reminders.delete(item)
        }
    }

    private func isFailed(_ state: SourceState) -> Bool {
        if case .failed = state { return true }
        return false
    }
}
