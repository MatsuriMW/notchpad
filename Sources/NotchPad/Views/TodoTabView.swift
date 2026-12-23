import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - Todo Tab：统一单列表（去四象限），Obsidian 日记任务 + Apple 提醒事项合流，置顶 → A → B → C → 普通

struct TodoTabView: View {
    let model: AppModel
    let spec: TabSpec
    let index: Int

    var body: some View {
        let accent = model.accent(index)
        let hasObsidian = model.config.obsidian != nil

        VStack(spacing: 8) {
            if let pinned = spec.pinned {
                PinnedCard(model: model, spec: pinned, state: model.pinned[index])
            }
            if hasObsidian || spec.primaryTodoListName != nil {
                TodoQuickInput(
                    model: model,
                    obsidian: model.obsidian,
                    reminders: model.reminders,
                    targetList: spec.primaryTodoListName,
                    placeholder: spec.placeholder,
                    accent: accent,
                    hasObsidian: hasObsidian
                )
            }
            UnifiedTodoList(
                model: model,
                obsidian: model.obsidian,
                reminders: model.reminders,
                pins: model.pins,
                spec: spec,
                accent: accent,
                hasObsidian: hasObsidian
            )
        }
    }
}

private struct TodoQuickInput: View {
    let model: AppModel
    @ObservedObject var obsidian: ObsidianState
    @ObservedObject var reminders: RemindersState
    let targetList: String?
    let placeholder: String?
    let accent: Color
    let hasObsidian: Bool

    @State private var draft = ""
    @State private var draftPriority: TaskPriority?
    @State private var feedback: (text: String, color: Color)?
    @State private var feedbackTask: Task<Void, Never>?

    private var hasDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var resolvedPlaceholder: String {
        if let placeholder { return placeholder }
        if hasObsidian && targetList != nil {
            return L.s("写一条待办 · ⏎ 记入日记 · ⌘⏎ 提醒事项", "New to-do · ⏎ Diary · ⌘⏎ Reminders")
        }
        if hasObsidian {
            return L.s("写一条待办到今日日记，回车保存", "Add to today's diary — press Return")
        }
        return L.s("写一条待办到提醒事项，回车保存", "Add a reminder — press Return")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            InputShell {
                Circle()
                    .fill(draftPriority.map(priorityColor) ?? (hasObsidian ? Theme.cyan : accent))
                    .frame(width: 7, height: 7)
                    .frame(width: 14)

                CaptureField(
                    model: model,
                    placeholder: resolvedPlaceholder,
                    text: $draft,
                    onCommandSubmit: submitToReminders
                ) {
                    if hasObsidian {
                        submitToDiary()
                    } else {
                        submitToReminders()
                    }
                }

                if hasDraft {
                    HStack(spacing: 4) {
                        if hasObsidian {
                            targetPill(label: L.s("⏎ 日记", "⏎ Diary"), color: Theme.cyan, action: submitToDiary)
                        }
                        if targetList != nil {
                            targetPill(label: hasObsidian ? L.s("⌘⏎ 提醒", "⌘⏎ Rem") : L.s("⏎ 提醒", "⏎ Rem"), color: Theme.pink, action: submitToReminders)
                        }
                    }
                }

                HStack(spacing: 3) {
                    ForEach(TaskPriority.allCases, id: \.self) { p in
                        let on = draftPriority == p
                        let c = priorityColor(p)
                        Button { draftPriority = on ? nil : p } label: {
                            Text(p.label)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(on ? Color.black : c.opacity(0.85))
                                .frame(width: 19, height: 18)
                                .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(on ? c : c.opacity(0.14)))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(on
                            ? L.s("取消优先级 \(p.label)", "Clear priority \(p.label)")
                            : L.s("设为优先级 \(p.label)", "Set priority \(p.label)"))
                    }
                }
            }

            if let feedback {
                HStack(spacing: 4) {
                    Circle().fill(feedback.color).frame(width: 4.5, height: 4.5)
                    Text(feedback.text)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(feedback.color.opacity(0.9))
                }
                .padding(.horizontal, 10)
                .transition(.opacity)
            }
        }
        .onDisappear {
            feedbackTask?.cancel()
            feedbackTask = nil
        }
    }

    private func targetPill(label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(color)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(color.opacity(0.14)))
                .overlay(Capsule().strokeBorder(color.opacity(0.32), lineWidth: 0.7))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func submitToDiary() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let priority = draftPriority
        draft = ""
        draftPriority = nil
        obsidian.append(text, priority: priority, spec: model.config.obsidian) {
            showFeedback(L.s("已记入今日日记", "Saved to today's diary"), color: Theme.cyan)
        }
    }

    private func submitToReminders() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard let targetList else {
            showFeedback(L.s("未配置提醒事项列表", "No Reminders list configured"), color: Theme.amber)
            return
        }
        let priority = draftPriority
        draft = ""
        draftPriority = nil
        reminders.add(text, list: targetList, priority: priority)
        showFeedback(L.s("已记入提醒事项", "Saved to Reminders"), color: Theme.pink)
    }

    private func showFeedback(_ text: String, color: Color) {
        feedbackTask?.cancel()
        withAnimation(.easeOut(duration: 0.14)) {
            feedback = (text: text, color: color)
        }
        feedbackTask = Task {
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                feedback = nil
            }
        }
    }
}

private struct UnifiedTodoList: View {
    let model: AppModel
    @ObservedObject var obsidian: ObsidianState
    @ObservedObject var reminders: RemindersState
    @ObservedObject var pins: PinState
    let spec: TabSpec
    let accent: Color
    let hasObsidian: Bool

    private var listNames: [String] { spec.todoListNames }

    private var mergedItems: [UnifiedTodoItem] {
        var items: [UnifiedTodoItem] = []
        if hasObsidian {
            items.append(contentsOf: obsidian.openTasks.map(UnifiedTodoItem.obsidian))
        }
        var seen = Set<String>()
        for name in listNames {
            for r in reminders.openItems(name) where seen.insert(r.id).inserted {
                items.append(.reminder(r))
            }
        }
        return items.sorted { lhs, rhs in
            let lk = lhs.sortKey(isPinned: pins.isPinned(lhs.pinKey), pinnedAt: pins.pinnedDate(lhs.pinKey))
            let rk = rhs.sortKey(isPinned: pins.isPinned(rhs.pinKey), pinnedAt: pins.pinnedDate(rhs.pinKey))
            return TodoOrdering.isBefore(lk, rk)
        }
    }

    private func isFocused(_ entry: UnifiedTodoItem) -> Bool {
        pins.isPinned(entry.pinKey) || entry.priority != nil
    }

    var body: some View {
        let items = mergedItems
        let focusedCount = items.filter(isFocused).count
        let showReminderInlineError = hasObsidian && !listNames.isEmpty && (reminders.state == .denied || isFailed(reminders.state))

        VStack(spacing: 6) {
            HStack(spacing: 8) {
                if focusedCount > 0 {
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
                    DayRangePicker(presets: model.dayPresets, selection: $obsidian.diaryDays, accent: Theme.cyan)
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
                Text(err)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.amber)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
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
            if hasObsidian, case .failed(let msg) = obsidian.state {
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

private struct UnifiedTodoRow: View {
    let model: AppModel
    let entry: UnifiedTodoItem
    @ObservedObject var obsidian: ObsidianState
    @ObservedObject var reminders: RemindersState
    let pins: PinState
    let isPinned: Bool
    let accent: Color
    let showObsidianDay: Bool
    let onToggleDone: () -> Void
    let onTogglePin: () -> Void
    let onSetPriority: (TaskPriority?) -> Void
    let onBeginEdit: () -> Void
    let onOpenSource: (() -> Void)?
    let onOpenWikiLink: (WikiLink) -> Void
    let onDelete: (_ includeChildren: Bool, _ onNeedsChildrenConfirm: ((Int) -> Void)?) -> Void

    @State private var hover = false
    @State private var pendingDeleteChildCount: Int?

    private var isEditingObsidian: Bool {
        if case .obsidian(let task) = entry {
            return obsidian.editingTaskID == task.id
        }
        return false
    }

    private var isEditingReminder: Bool {
        if case .reminder(let item) = entry {
            return reminders.editingItemID == item.id
        }
        return false
    }

    private var isEditing: Bool {
        isEditingObsidian || isEditingReminder
    }

    private var ringColor: Color {
        if let p = entry.priority { return priorityColor(p) }
        if case .obsidian(let t) = entry {
            return obsidianKeywordColor(t.keyword, fallback: accent)
        }
        return accent
    }

    private var sourceLabel: String {
        switch entry {
        case .obsidian(let t):
            return showObsidianDay ? "\(L.s("日记", "Diary")) · \(Fmt.dayLabel(t.day))" : L.s("日记", "Diary")
        case .reminder:
            return L.s("提醒", "Reminder")
        }
    }

    private var sourceColor: Color {
        switch entry {
        case .obsidian: return Theme.cyan
        case .reminder: return accent
        }
    }

    private var childLineCount: Int {
        entry.obsidianTask?.childLineCount ?? 0
    }

    private var wikiLinks: [WikiLink] {
        WikiLinkParser.extractLinks(from: entry.richTitle)
    }

    var body: some View {
        Group {
            if isEditingObsidian, case .obsidian(let task) = entry {
                ItemEditorCard(
                    model: model,
                    sourceLabel: "\(L.s("日记", "Diary")) · \(task.fileName)",
                    sourceColor: Theme.cyan,
                    accent: Theme.cyan,
                    isObsidian: true,
                    childLineCount: task.childLineCount,
                    isPinned: isPinned,
                    priority: task.priority,
                    draft: $obsidian.editDraft,
                    onSave: { obsidian.endEdit(save: true, spec: model.config.obsidian, pins: pins) },
                    onCancel: { obsidian.endEdit(save: false, spec: model.config.obsidian, pins: pins) },
                    onDelete: { includeChildren in
                        onDelete(includeChildren, nil)
                    },
                    onTogglePin: onTogglePin,
                    onSetPriority: onSetPriority,
                    onOpenSource: onOpenSource,
                    onOpenWikiLink: onOpenWikiLink
                )
            } else if isEditingReminder, case .reminder(let item) = entry {
                ItemEditorCard(
                    model: model,
                    sourceLabel: "\(L.s("提醒", "Reminder")) · \(item.list)",
                    sourceColor: accent,
                    accent: accent,
                    isObsidian: false,
                    childLineCount: 0,
                    isPinned: isPinned,
                    priority: item.priority,
                    draft: $reminders.editDraft,
                    onSave: { reminders.endEdit(save: true) },
                    onCancel: { reminders.endEdit(save: false) },
                    onDelete: { _ in onDelete(false, nil) },
                    onTogglePin: onTogglePin,
                    onSetPriority: onSetPriority
                )
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    rowBody
                    if let count = pendingDeleteChildCount {
                        HStack(spacing: 7) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.amber)
                            Text(L.s("含 \(count) 行子项，连同删除？", "Delete with \(count) child line(s)?"))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.text.opacity(0.9))
                            Spacer()
                            Button(L.s("取消", "Cancel")) {
                                pendingDeleteChildCount = nil
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.dim)
                            Button(L.s("确认", "Confirm")) {
                                pendingDeleteChildCount = nil
                                onDelete(true, nil)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.pink))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.pink.opacity(0.10)))
                    }
                }
                .padding(.vertical, 5)
                .padding(.horizontal, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(hover ? Theme.hover : (isPinned ? Theme.amber.opacity(0.05) : .clear))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Theme.amber.opacity(isPinned ? 0.22 : 0), lineWidth: 1)
                        )
                )
                .contentShape(Rectangle())
                .onHover { hover = $0 }
                .contextMenu { contextMenuItems }
            }
        }
    }

    private var rowBody: some View {
        HStack(alignment: .top, spacing: 7) {
            Button(action: onToggleDone) {
                Circle()
                    .strokeBorder(ringColor, lineWidth: 1.35)
                    .frame(width: 14, height: 14)
                    .frame(width: 20, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(entryIsObsidian ? L.s("写回日记：标记 DONE", "Mark DONE in diary") : L.s("标记完成", "Mark done"))

            if isPinned {
                Button(action: onTogglePin) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Theme.amber)
                        .frame(width: 14, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("取消置顶", "Unpin"))
            }

            if let p = entry.priority {
                let c = priorityColor(p)
                Button { onSetPriority(TaskPriority.next(after: p)) } label: {
                    Text(p.label)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(c)
                        .frame(width: 16, height: 15)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(c.opacity(0.16)))
                        .padding(.top, 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("点一下切换优先级 A→B→C→无", "Click to cycle priority A→B→C→None"))
            }

            if case .obsidian(let t) = entry, !t.isCheckbox && t.keyword != "TODO" {
                let kc = obsidianKeywordColor(t.keyword, fallback: accent)
                Text(t.keyword)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(kc)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(kc.opacity(0.14)))
                    .padding(.top, 2)
            }

            WikiLinkText(
                text: entry.richTitle,
                font: .system(size: 13, weight: isPinned ? .medium : .regular),
                color: Theme.text,
                lineLimit: 2
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 1)
            .contentShape(Rectangle())
            .onTapGesture(perform: onBeginEdit)
            .help(L.s("点击编辑条目", "Click to edit"))

            if hover {
                HStack(spacing: 3) {
                    if !isPinned {
                        Button(action: onTogglePin) {
                            Image(systemName: "pin")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Theme.dim)
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L.s("置顶", "Pin"))
                    }
                    if entry.priority == nil {
                        Button { onSetPriority(.a) } label: {
                            Text("A")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(Theme.pink.opacity(0.85))
                                .frame(width: 17, height: 16)
                                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.pink.opacity(0.12)))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L.s("设为优先级 A", "Set priority A"))
                    }
                    Button(action: onBeginEdit) {
                        Image(systemName: "pencil")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Theme.dim)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L.s("编辑", "Edit"))

                    if let onOpenSource {
                        Button(action: onOpenSource) {
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Theme.cyan.opacity(0.85))
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L.s("在 Obsidian 中打开", "Open in Obsidian"))
                    }

                    Button { requestDelete() } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Theme.pink.opacity(0.8))
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L.s("删除", "Delete"))
                }
            }

            Text(sourceLabel)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(sourceColor.opacity(0.75))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(sourceColor.opacity(0.10)))
                .padding(.top, 2)
        }
    }

    @ViewBuilder
    private var contextMenuItems: some View {
        Button(isPinned ? L.s("取消置顶", "Unpin") : L.s("置顶", "Pin"), action: onTogglePin)
        Menu(L.s("优先级", "Priority")) {
            ForEach(TaskPriority.allCases, id: \.self) { p in
                Button {
                    onSetPriority(p)
                } label: {
                    if entry.priority == p {
                        Label(p.label, systemImage: "checkmark")
                    } else {
                        Text(p.label)
                    }
                }
            }
            Divider()
            Button(L.s("无优先级", "None")) { onSetPriority(nil) }
        }
        Divider()
        Button(L.s("编辑", "Edit"), action: onBeginEdit)
        if let onOpenSource {
            Button(L.s("在 Obsidian 中打开", "Open in Obsidian"), action: onOpenSource)
        }
        if entryIsObsidian && !wikiLinks.isEmpty {
            Divider()
            ForEach(wikiLinks, id: \.self) { link in
                Button(L.s("打开双链「\(link.displayText)」", "Open link “\(link.displayText)”")) {
                    onOpenWikiLink(link)
                }
            }
        }
        Divider()
        Button(L.s("删除", "Delete"), role: .destructive) { requestDelete() }
    }

    private func requestDelete() {
        if childLineCount > 0 {
            withAnimation(.easeOut(duration: 0.14)) {
                pendingDeleteChildCount = childLineCount
            }
        } else {
            onDelete(false) { count in
                withAnimation(.easeOut(duration: 0.14)) {
                    pendingDeleteChildCount = count
                }
            }
        }
    }

    private var entryIsObsidian: Bool {
        if case .obsidian = entry { return true }
        return false
    }
}

private func obsidianKeywordColor(_ keyword: String, fallback: Color) -> Color {
    switch keyword {
    case "DOING", "NOW": return Theme.green
    case "TOREVIEW": return Theme.cyan
    case "PAUSED", "WAITING", "SUSPENDED", "MAYBE": return Theme.amber
    case "DONE", "CANCELED", "CANCELLED", "FAILED": return Theme.faint
    default: return fallback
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
