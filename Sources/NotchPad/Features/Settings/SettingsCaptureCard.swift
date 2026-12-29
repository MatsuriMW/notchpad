import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Settings card for global wake hotkey recording, capture shortcuts legend, and Obsidian / Apple Notes diary settings.
struct SettingsCaptureCard: View {
    @ObservedObject var model: AppModel
    @State private var notesFolderDraft = ""
    @State private var knownNotesFolders: [String] = []
    @State private var notesFolderFieldID = UUID()
    @FocusState private var notesFolderFocused: Bool

    var body: some View {
        let isObsidian = model.diarySource.isObsidian
        SettingsCard(
            title: isObsidian ? L.s("录入与日记", "Capture & Diary") : L.s("录入与备忘录", "Capture & Notes"),
            icon: "keyboard"
        ) {
            VStack(alignment: .leading, spacing: 9) {
                globalHotKeyRow
                Divider().overlay(Theme.hairline)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 12) {
                        if isObsidian {
                            shortcutLegend(key: "⌘⏎", label: L.s("记入日记", "Save to diary"), color: Theme.cyan)
                            shortcutLegend(key: "⇧⏎", label: L.s("无序子块", "Child bullet"), color: Theme.dim)
                            shortcutLegend(key: "⏎ / ⇥", label: L.s("换行 · 缩进", "Newline · Indent"), color: Theme.dim)
                        } else {
                            shortcutLegend(key: "⌘⏎", label: L.s("记入备忘录", "Save to Notes"), color: Theme.green)
                            shortcutLegend(key: "⇧⏎", label: L.s("无序子块", "Child bullet"), color: Theme.dim)
                            shortcutLegend(key: "⏎ / ⇥", label: L.s("换行 · 缩进", "Newline · Indent"), color: Theme.dim)
                        }
                    }
                    Text(L.s("右键录入框可设为提醒事项或优先级（快捷键 ⇧⌘⏎ 记入提醒）",
                             "Right-click the capture box to save to Reminders or set priority (shortcut: ⇧⌘⏎)"))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.faint)
                }

                Divider().overlay(Theme.hairline)
                if !isObsidian, let notesSpec = model.diarySource.notesSpec {
                    notesFolderRow(notesSpec)
                    Divider().overlay(Theme.hairline)
                }

                HStack(spacing: 8) {
                    Text(isObsidian
                        ? L.s("日记默认回溯天数", "Default diary lookback")
                        : L.s("备忘录默认回溯天数", "Default notes lookback"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.text.opacity(0.9))
                    Spacer()
                    DayRangePicker(
                        presets: model.dayPresets,
                        selection: Binding(
                            get: { model.diarySource.resolvedDays },
                            set: { model.setObsidianDefaultDays($0) }
                        ),
                        accent: isObsidian ? Theme.cyan : Theme.green,
                        model: model,
                        allowCustom: true,
                        customRange: DayRangePolicy.diary.allowedRange
                    )
                }

                Divider().overlay(Theme.hairline)
                let boundary = model.diarySource.resolvedDayBoundary
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(isObsidian
                            ? L.s("日记日切时间", "Diary day boundary")
                            : L.s("备忘录日切时间", "Notes day boundary"))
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
                                    .background(Capsule().fill(on ? (isObsidian ? Theme.cyan : Theme.green) : Theme.field))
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
                                .foregroundStyle(isObsidian ? Theme.cyan : Theme.green)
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
                         ? L.s("每天 \(boundary.formatted) 前仍归入前一天的待办、Doing 与 Done；日程时间轴仍按自然日。",
                               "Before \(boundary.formatted), Todo, Doing & Done belong to the previous day. Calendar stays natural-day.")
                         : L.s("按自然日 00:00 切换待办、Doing 与 Done。",
                               "Todo, Doing & Done roll over at midnight (00:00)."))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.faint)
                }
            }
        }
        .onAppear {
            if let notesSpec = model.diarySource.notesSpec {
                notesFolderDraft = notesSpec.resolvedFolder
                if !model.demo {
                    Task {
                        knownNotesFolders = await AppleNotesDiaryStore.listFolders()
                    }
                }
            }
        }
    }

    private func notesFolderRow(_ spec: AppleNotesDiarySpec) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(L.s("当前绑定：macOS 备忘录", "Source: Apple Notes"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.text.opacity(0.92))
                    Text(L.s("未配置 Obsidian 时，按天在该文件夹里读写大纲笔记（如 \(spec.resolvedDateFormat)）。",
                             "When Obsidian isn't configured, daily outline notes are stored in this folder."))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.faint)
                }
                Spacer(minLength: 6)
                TextField("NotchPad", text: $notesFolderDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .frame(width: 116)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.black.opacity(0.42))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.8))
                    )
                    .focused($notesFolderFocused)
                    .onSubmit { model.setNotesDiaryFolder(notesFolderDraft) }
                    .onChange(of: notesFolderFocused) { _, f in
                        model.setFieldFocused(notesFolderFieldID, f)
                        if !f && notesFolderDraft.trimmingCharacters(in: .whitespacesAndNewlines) != spec.resolvedFolder {
                            model.setNotesDiaryFolder(notesFolderDraft)
                        }
                    }
                    .onDisappear { model.setFieldFocused(notesFolderFieldID, false) }

                if !knownNotesFolders.isEmpty {
                    Menu {
                        ForEach(knownNotesFolders, id: \.self) { folder in
                            Button(folder) {
                                notesFolderDraft = folder
                                model.setNotesDiaryFolder(folder)
                            }
                        }
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.green)
                            .frame(width: 22, height: 22)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.field))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(L.s("选择已有备忘录文件夹", "Choose existing Notes folder"))
                }
            }
        }
    }

    private var globalHotKeyRow: some View {
        let active = model.activeHotKey
        let caption = hotKeyStatusCaption()
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L.s("全局唤醒快捷键", "Global Wake Shortcut"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.text.opacity(0.92))
                Text(caption.text)
                    .font(.system(size: 10))
                    .foregroundStyle(caption.color)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)

            Button {
                if model.recordingHotKey {
                    model.stopRecordingHotKey()
                } else {
                    model.startRecordingHotKey()
                }
            } label: {
                KeycapBadge(
                    text: model.recordingHotKey
                        ? L.s("按键中…", "Listening…")
                        : (active?.displayString ?? L.s("未设置", "Not Set")),
                    foreground: model.recordingHotKey ? Theme.cyan : (active != nil ? Theme.text : Theme.faint),
                    background: model.recordingHotKey ? Theme.cyan.opacity(0.14) : Theme.field,
                    border: model.recordingHotKey ? Theme.cyan.opacity(0.55) : Theme.hairline,
                    pill: true,
                    tracking: model.recordingHotKey || active == nil ? 0 : 1.0
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(model.recordingHotKey
                  ? L.s("点击或按 Esc 取消录制", "Click or press Esc to cancel")
                  : L.s("点击录制全局唤醒快捷键", "Click to record global shortcut"))

            if !model.recordingHotKey && active != .defaultToggle {
                Button { model.resetHotKeyToDefault() } label: {
                    Text(L.s("默认", "Reset"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.dim)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(Theme.field))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(L.s("恢复默认快捷键 ⌥⇧N", "Reset to default ⌥⇧N"))
            }

            if !model.recordingHotKey && active != nil {
                Button { model.disableHotKey() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Theme.dim)
                        .frame(width: 19, height: 19)
                        .background(Circle().fill(Theme.field))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(L.s("关闭全局快捷键", "Disable global shortcut"))
            }
        }
    }

    private func hotKeyStatusCaption() -> (text: String, color: Color) {
        if model.recordingHotKey, let notice = model.hotKeyNotice {
            return (notice, Theme.amber)
        }
        if model.recordingHotKey {
            return (L.s("按下新的组合键（按 Esc 取消）", "Press a key combo (Esc to cancel)"), Theme.cyan)
        }
        if model.hotKeyRegistrationFailed {
            return (L.s("快捷键已被系统或其他应用占用，请更换组合键", "Shortcut is already in use — pick another"), Theme.amber)
        }
        if case .invalid(let raw) = model.config.resolvedHotKey {
            return (L.s("config.json 中的「\(raw)」无效，请重新录制", "Invalid shortcut “\(raw)” in config.json"), Theme.amber)
        }
        if model.activeHotKey != nil {
            return (L.s("在当前屏幕（含外接显示器）顶部居中唤醒或收起", "Toggle at top center of the active display (including external monitors)"), Theme.faint)
        }
        return (L.s("已关闭，仅通过悬停刘海唤醒", "Disabled — hover the notch to open"), Theme.faint)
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
