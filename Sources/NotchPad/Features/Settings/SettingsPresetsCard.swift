import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Settings card for non-destructive scene presets, custom user presets, and rolling config snapshots.
struct SettingsPresetsCard: View {
    @ObservedObject var model: AppModel
    @StateObject private var feedback = CaptureFeedbackState()

    @State private var showingSaveForm = false
    @State private var newPresetName = ""
    @State private var showingHistory = false
    @State private var saveFieldID = UUID()
    @FocusState private var saveFieldFocused: Bool

    var body: some View {
        SettingsCard(title: L.s("场景预设与备份", "Presets & Snapshots"), icon: "square.stack.3d.up") {
            VStack(alignment: .leading, spacing: 11) {
                builtInSection
                Divider().overlay(Theme.hairline)
                userPresetsSection

                if !model.configSnapshots.isEmpty {
                    Divider().overlay(Theme.hairline)
                    snapshotsSection
                }

                CaptureFeedbackRow(state: feedback)
            }
        }
        .onAppear {
            model.refreshPresetLibrary()
        }
    }

    // MARK: - Built-in Scene Presets

    private var builtInSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L.s("内置场景（无损切换）", "Built-in Scenes (Non-destructive)"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.text.opacity(0.92))
                Text(L.s("仅调整模块显示与顺序，保留 Obsidian、备忘录、日历、GitHub、快捷键等个人设置；未展示的模块会隐藏而非删除。",
                         "Reorders and toggles modules while keeping your Obsidian, Notes, Calendar, GitHub, and shortcut settings intact."))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.faint)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(BuiltInScenePreset.allCases) { preset in
                    builtInCard(preset)
                }
            }
        }
    }

    private func builtInCard(_ preset: BuiltInScenePreset) -> some View {
        let isActive = preset.matchesVisibleTabs(model.visibleTabs)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(preset.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isActive ? Theme.cyan : Theme.text.opacity(0.9))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if isActive {
                    Text(L.s("当前", "Active"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Theme.cyan)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Theme.cyan.opacity(0.14)))
                } else {
                    Button {
                        if model.applyBuiltInPreset(preset) {
                            feedback.show(L.s("已切换为「\(preset.title)」", "Switched to \(preset.title)"), color: Theme.cyan)
                        }
                    } label: {
                        Text(L.s("应用", "Apply"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Theme.text.opacity(0.85))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Theme.field))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(preset.summary)
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.faint)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(isActive ? 0.36 : 0.22))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(isActive ? Theme.cyan.opacity(0.32) : Theme.hairline, lineWidth: 0.7)
                )
        )
    }

    // MARK: - User Presets

    private var userPresetsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(L.s("我的预设", "My Presets"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.text.opacity(0.92))
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        showingSaveForm.toggle()
                        if showingSaveForm {
                            model.makeKey()
                            DispatchQueue.main.async { saveFieldFocused = true }
                        } else {
                            newPresetName = ""
                            saveFieldFocused = false
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: showingSaveForm ? "xmark" : "plus")
                            .font(.system(size: 8.5, weight: .bold))
                        Text(showingSaveForm ? L.s("取消", "Cancel") : L.s("保存当前", "Save Current"))
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(showingSaveForm ? Theme.dim : Theme.cyan)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(showingSaveForm ? Theme.field : Theme.cyan.opacity(0.14)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            if showingSaveForm {
                HStack(spacing: 6) {
                    TextField(
                        "",
                        text: $newPresetName,
                        prompt: Text(L.s("输入预设名称，如「日常开发」", "Preset name, e.g. Daily Dev"))
                            .foregroundColor(Theme.faint)
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.text)
                    .focused($saveFieldFocused)
                    .onSubmit(commitNewPreset)
                    .onChange(of: saveFieldFocused) { _, focused in
                        model.setFieldFocused(saveFieldID, focused)
                    }
                    .onDisappear {
                        model.setFieldFocused(saveFieldID, false)
                    }

                    let canSave = !newPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Button(action: commitNewPreset) {
                        Text(L.s("保存", "Save"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(canSave ? Color.black : Theme.faint)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(canSave ? Theme.cyan : Theme.field))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.black.opacity(0.42))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.cyan.opacity(0.35), lineWidth: 0.8))
                )
            }

            if model.userPresets.isEmpty {
                Text(L.s("还没有自定义预设。点击「保存当前」存档完整个人配置。", "No saved presets yet. Click Save Current to keep a full snapshot."))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.faint)
            } else {
                VStack(spacing: 4) {
                    ForEach(model.userPresets) { preset in
                        userPresetRow(preset)
                    }
                }
            }
        }
    }

    private func userPresetRow(_ preset: UserPreset) -> some View {
        HStack(spacing: 7) {
            VStack(alignment: .leading, spacing: 1.5) {
                Text(preset.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.92))
                    .lineLimit(1)
                Text(ConfigPresetEngine.visibleSummary(for: preset.config))
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.faint)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)

            Button {
                if model.applyUserPreset(preset) {
                    feedback.show(L.s("已应用「\(preset.name)」", "Applied “\(preset.name)”"), color: Theme.green)
                }
            } label: {
                Text(L.s("应用", "Apply"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.9))
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.field))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            Button {
                if model.saveCurrentAsUserPreset(name: preset.name, updatingID: preset.id) {
                    feedback.show(L.s("已更新「\(preset.name)」", "Updated “\(preset.name)”"), color: Theme.cyan)
                }
            } label: {
                Text(L.s("更新", "Update"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.dim)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.field.opacity(0.75)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(L.s("用当前配置覆盖此预设", "Overwrite this preset with current config"))

            ToolbarIconButton(systemName: "trash", color: Theme.faint, size: 9.5, frameSize: 20, helpText: L.s("删除预设", "Delete preset")) {
                model.deleteUserPreset(preset)
                feedback.show(L.s("已删除「\(preset.name)」", "Deleted “\(preset.name)”"), color: Theme.dim)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(0.22))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.7))
        )
    }

    // MARK: - Snapshots & Legacy Backup Rescue

    private var snapshotsSection: some View {
        let displayed = showingHistory ? model.configSnapshots : Array(model.configSnapshots.prefix(1))
        let extraCount = model.configSnapshots.count - 1
        let hasLegacyBackup = model.configSnapshots.contains(where: \.isLegacyBackup)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(L.s("历史快照", "Snapshots"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.text.opacity(0.92))
                Text(
                    hasLegacyBackup
                        ? L.s("自动保留最近 \(ConfigPresetStore.maxSnapshots) 份（另含旧备份）", "Last \(ConfigPresetStore.maxSnapshots) (+ legacy backup)")
                        : L.s("自动保留最近 \(ConfigPresetStore.maxSnapshots) 份", "Last \(ConfigPresetStore.maxSnapshots)")
                )
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.faint)
                Spacer()
                if extraCount > 0 {
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) { showingHistory.toggle() }
                    } label: {
                        Text(showingHistory ? L.s("收起", "Hide") : L.s("查看全部 \(model.configSnapshots.count) 份", "Show all \(model.configSnapshots.count)"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.dim)
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(spacing: 4) {
                ForEach(displayed) { snap in
                    snapshotRow(snap)
                }
            }
        }
    }

    private func snapshotRow(_ snap: ConfigSnapshot) -> some View {
        HStack(spacing: 7) {
            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    Text(snap.reason)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.text.opacity(0.88))
                        .lineLimit(1)
                    if snap.isLegacyBackup {
                        Text(L.s("旧版备份", "Legacy"))
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Theme.amber)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Theme.amber.opacity(0.14)))
                    }
                }
                Text("\(relativeTime(snap.createdAt)) · \(ConfigPresetEngine.visibleSummary(for: snap.config))")
                    .font(.system(size: 9.5))
                    .monospacedDigit()
                    .foregroundStyle(Theme.faint)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)

            Button {
                if model.restoreConfigSnapshot(snap) {
                    feedback.show(L.s("已恢复快照", "Snapshot restored"), color: Theme.amber)
                }
            } label: {
                Text(L.s("恢复", "Restore"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(snap.isLegacyBackup ? Color.black : Theme.amber)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(snap.isLegacyBackup ? Theme.amber : Theme.amber.opacity(0.14)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(snap.isLegacyBackup ? 0.32 : 0.20))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(snap.isLegacyBackup ? Theme.amber.opacity(0.30) : Theme.hairline, lineWidth: 0.7)
                )
        )
    }

    private func commitNewPreset() {
        let trimmed = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if model.saveCurrentAsUserPreset(name: trimmed) {
            newPresetName = ""
            saveFieldFocused = false
            showingSaveForm = false
            feedback.show(L.s("已保存预设「\(trimmed)」", "Saved preset “\(trimmed)”"), color: Theme.green)
        }
    }

    private func relativeTime(_ date: Date) -> String {
        let sec = Int(max(0, Date().timeIntervalSince(date)))
        if sec < 60 { return L.s("刚刚", "Just now") }
        let min = sec / 60
        if min < 60 { return L.s("\(min) 分钟前", "\(min)m ago") }
        let hr = min / 60
        if hr < 24 { return L.s("\(hr) 小时前", "\(hr)h ago") }
        return L.s("\(hr / 24) 天前", "\(hr / 24)d ago")
    }
}
