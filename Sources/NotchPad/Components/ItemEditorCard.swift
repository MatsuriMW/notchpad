import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Unified inline editor card shared across Obsidian diary, Apple Notes, Reminders, and bound Markdown pipeline items.
enum EditorItemSource {
    case obsidian
    case appleNotes
    case reminder
    case pipelineFile
}

struct ItemEditorCard: View {
    let model: AppModel
    let sourceLabel: String
    let sourceColor: Color
    let accent: Color
    let source: EditorItemSource
    let childLineCount: Int
    let isPinned: Bool
    let priority: TaskPriority?
    @Binding var draft: String
    let onSave: () -> Void
    let onCancel: () -> Void
    let onDelete: (_ includeChildren: Bool) -> Void
    var onTogglePin: (() -> Void)? = nil
    var onSetPriority: ((TaskPriority?) -> Void)? = nil
    var dueDate: Date? = nil
    var dateOnly = false
    var onSetDueDate: ((Date?) -> Void)? = nil
    var onSendToReminders: ((Date?) -> Void)? = nil
    var onOpenSource: (() -> Void)? = nil
    var onOpenWikiLink: ((WikiLink) -> Void)? = nil
    var contextFilePath: String? = nil

    @State private var editorHeight: CGFloat = 26
    @State private var confirmingDeleteChildren = false
    @State private var showingAlarmPopover = false

    private var canSave: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var supportsWikiLinks: Bool {
        source != .appleNotes && model.diarySource.isObsidian
    }

    private var entities: [InlineActionEntity] {
        InlineEntityParser.filterActionEntities(from: draft, allowWikiLinks: supportsWikiLinks)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Top source badge & quick actions
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(sourceColor)
                        .frame(width: 5, height: 5)
                    Text(sourceLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(sourceColor)
                        .lineLimit(1)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(sourceColor.opacity(0.13)))

                Spacer(minLength: 4)

                if let onSetPriority {
                    HStack(spacing: 3) {
                        ForEach(TaskPriority.allCases, id: \.self) { p in
                            let on = priority == p
                            let c = priorityColor(p)
                            Button { onSetPriority(on ? nil : p) } label: {
                                Text(p.label)
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(on ? Color.black : c.opacity(0.85))
                                    .frame(width: 18, height: 17)
                                    .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous)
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

                if source != .reminder, let onSendToReminders {
                    DropdownMenuTrigger(
                        entries: {
                            var items: [DropdownMenuEntry] = ReminderPreset.availablePresets().map { preset in
                                .action(title: preset.label(zh: L.zh)) {
                                    onSendToReminders(preset.resolveDate())
                                }
                            }
                            items.append(.separator)
                            items.append(.action(title: L.s("自定义时间…", "Custom time…")) {
                                showingAlarmPopover = true
                            })
                            items.append(.action(title: L.s("仅发送到提醒事项（不设时间）", "Send without alarm")) {
                                onSendToReminders(nil)
                            })
                            return items
                        },
                        helpText: L.s("发送到 Apple 提醒事项并设闹钟", "Send to Apple Reminders with alarm"),
                        clipCapsule: false
                    ) { isHovered in
                        Image(systemName: "bell")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Theme.amber.opacity(isHovered ? 1.0 : 0.88))
                            .frame(width: 20, height: 18)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(isHovered ? Theme.amber.opacity(0.14) : Theme.field))
                    }
                    .reminderSchedule(isPresented: $showingAlarmPopover, model: model, onSelect: onSendToReminders)
                }

                if let onTogglePin {
                    Button(action: onTogglePin) {
                        Image(systemName: isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isPinned ? Theme.amber : Theme.dim)
                            .frame(width: 20, height: 18)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isPinned ? Theme.amber.opacity(0.15) : Theme.field))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(isPinned ? L.s("取消置顶", "Unpin") : L.s("置顶", "Pin"))
                }

                if source != .reminder, let onOpenSource {
                    Button(action: onOpenSource) {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Theme.dim)
                            .frame(width: 20, height: 18)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.field))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(source == .appleNotes
                        ? DiaryTaskOrigin.appleNotes.openSourceHelpLabel
                        : DiaryTaskOrigin.obsidian.openSourceHelpLabel)
                }
            }

            // Shared native AppKit editor supporting [[WikiLink]] double-bracket wrapping & pair wrapping
            OutlineCaptureEditor(
                model: model,
                text: $draft,
                measuredHeight: $editorHeight,
                placeholder: editorPrompt,
                mode: .singleLineReturnSubmit,
                allowShiftReturnNewline: true,
                showSubmitContextMenu: false,
                minHeight: 24,
                maxHeight: 112,
                autoFocusOnAppear: true,
                onPrimarySubmit: {
                    if canSave { onSave() }
                },
                onSecondarySubmit: {
                    if canSave { onSave() }
                }
            )
            .frame(height: max(24, min(editorHeight, 112)))
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.black.opacity(0.48))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(accent.opacity(0.45), lineWidth: 1)
                    )
            )

            // Inline alarm schedule controls for Apple Reminders items
            if source == .reminder, let onSetDueDate {
                ReminderEditorScheduleRow(
                    model: model,
                    dueDate: dueDate, dateOnly: dateOnly,
                    onSetDueDate: onSetDueDate
                )
            }

            // Live entity chips strip (WikiLinks / URLs / paths / filenames)
            if !entities.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        ForEach(entities, id: \.self) { entity in
                            entityChip(entity)
                        }
                    }
                }
                .scrollIndicators(.never)
            }

            // Bottom action bar
            HStack(spacing: 8) {
                if confirmingDeleteChildren {
                    Button {
                        confirmingDeleteChildren = false
                        onDelete(true)
                    } label: {
                        Text(L.s("含 \(childLineCount) 行子项 · 确认删除", "Delete with \(childLineCount) child line(s)"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Theme.pink))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button(L.s("取消", "Cancel")) {
                        confirmingDeleteChildren = false
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.dim)
                } else {
                    Button {
                        if childLineCount > 0 {
                            confirmingDeleteChildren = true
                        } else {
                            onDelete(false)
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "trash")
                                .font(.system(size: 9.5, weight: .medium))
                            Text(L.s("删除", "Delete"))
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(Theme.pink.opacity(0.88))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.pink.opacity(0.10)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 4)

                if !confirmingDeleteChildren {
                    Text(L.s("Esc 取消 · ⏎ 保存 · ⇧⏎ 换行", "Esc Cancel · ⏎ Save · ⇧⏎ Newline"))
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.faint)
                        .lineLimit(1)
                }

                Button(L.s("取消", "Cancel"), action: onCancel)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.dim)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())

                Button(action: onSave) {
                    Text(L.s("保存", "Save"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(canSave ? Color.black : Theme.faint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(canSave ? accent : Theme.field))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(accent.opacity(0.28), lineWidth: 1)
                )
        )
    }

    @ViewBuilder
    private func entityChip(_ entity: InlineActionEntity) -> some View {
        switch entity {
        case .wikiLink(let link):
            Button { onOpenWikiLink?(link) } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: "link")
                        .font(.system(size: 8.5, weight: .bold))
                    Text(link.displayText)
                        .lineLimit(1)
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.violet)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Theme.violet.opacity(0.16)))
                .overlay(Capsule().strokeBorder(Theme.violet.opacity(0.3), lineWidth: 0.7))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(onOpenWikiLink == nil)
            .help(supportsWikiLinks
                ? L.s("在 Obsidian 中打开「\(link.obsidianTarget)」", "Open “\(link.obsidianTarget)” in Obsidian")
                : link.raw)

        case .webLink(let web):
            let compact = InlineEntityFormatter.formatWebLink(web, maxLength: 30).displayText
            Button { model.openWebLink(web) } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: "globe")
                        .font(.system(size: 8.5, weight: .semibold))
                    Text(compact)
                        .lineLimit(1)
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.cyan)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Theme.cyan.opacity(0.14)))
                .overlay(Capsule().strokeBorder(Theme.cyan.opacity(0.28), lineWidth: 0.7))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(web.urlString)

        case .filePath(let fp):
            let parts = InlineEntityFormatter.formatFilePath(fp, maxDirectoryLength: 18)
            Button { model.openOrCopyFilePath(fp, contextFilePath: contextFilePath) } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: fp.isDirectory ? "folder" : "doc.text")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Theme.dim)
                    Text(parts.fullCompactText)
                        .lineLimit(1)
                }
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.text.opacity(0.86))
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Theme.field))
                .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.7))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(fp.raw)

        case .fileName(let fn):
            Button { model.openOrCopyFileName(fn, contextFilePath: contextFilePath) } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: "doc")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Theme.dim)
                    Text(fn.displayText)
                        .lineLimit(1)
                }
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.text.opacity(0.86))
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Theme.field))
                .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.7))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(fn.raw)
        }
    }

    private var editorPrompt: String {
        switch source {
        case .obsidian, .pipelineFile:
            return L.s("编辑内容（支持选中按 [ 两次包 [[双链]]）", "Edit item (select + press [ twice for [[WikiLink]])")
        case .appleNotes:
            return L.s("编辑备忘录条目内容", "Edit note item")
        case .reminder:
            return supportsWikiLinks
                ? L.s("编辑提醒事项（支持 [[双链]]）", "Edit reminder (supports [[WikiLink]])")
                : L.s("编辑提醒事项内容", "Edit reminder title")
        }
    }
}
