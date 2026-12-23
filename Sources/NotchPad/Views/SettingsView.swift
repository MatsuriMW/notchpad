import SwiftUI

/// 内置设置面板：调整模块顺序与显示开关、Obsidian 默认天数、快捷键说明及通用偏好。
struct SettingsView: View {
    @ObservedObject var model: AppModel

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
                    generalCard
                }
                .padding(.bottom, 4)
            }
            .scrollIndicators(.never)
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
        case .github: return "PR & Issue"
        case .pipeline: return L.s("流水线", "Pipeline")
        case .sections: return L.s("分段", "Sections")
        case .done: return "Done"
        case .jots: return L.s("速记", "Jots")
        }
    }

    private func tabSummary(_ tab: TabSpec) -> String {
        switch tab.type {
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
