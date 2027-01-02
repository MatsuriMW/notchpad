import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Settings card for reordering and toggling modules.
struct SettingsModulesCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var github: GitHubState

    var body: some View {
        let tabs = model.config.tabs
        let enabledCount = tabs.filter(\.isEnabled).count

        SettingsCard(title: L.s("模块顺序与显示", "Modules & Order"), icon: "square.grid.2x2") {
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

    private func kindLabel(_ kind: TabSpec.Kind) -> String {
        switch kind {
        case .todo: return "Todo"
        case .doing: return "Doing"
        case .calendar: return L.s("日程", "Calendar")
        case .github: return "PR & Issue"
        case .pipeline: return L.s("流水线", "Pipeline")
        case .sections: return L.s("分段", "Sections")
        case .done: return "Done"
        case .jots: return L.s("速记", "Jots")
        case .thread: return L.s("发送到X", "Post to X")
        }
    }

    private func tabSummary(_ tab: TabSpec) -> String {
        switch tab.type {
        case .calendar:
            let names = tab.resolvedCalendarSelectors
            return names.isEmpty ? L.s("未选分类", "No calendars") : names.joined(separator: "、")
        case .github:
            let track = tab.resolvedGitHubConfig
            if track.scope == .account {
                let extraCount = track.activeExtraRepoRefs.count
                if !github.viewerLogin.isEmpty {
                    return extraCount > 0
                        ? "@\(github.viewerLogin) · " + L.s("全部 +\(extraCount)", "All +\(extraCount)")
                        : "@\(github.viewerLogin) · " + L.s("全部仓库", "All repos")
                }
                return extraCount > 0
                    ? L.s("全部仓库 +\(extraCount)", "All repos +\(extraCount)")
                    : L.s("全部仓库", "All repos")
            }
            let n = track.activeExtraRepoRefs.count
            return L.s("\(n) 个仓库", "\(n) repos")
        case .todo:
            return tab.primaryTodoListName
                ?? (model.diarySource.isObsidian ? L.s("Obsidian 日记", "Obsidian diary") : L.s("macOS 备忘录", "Apple Notes"))
        case .doing:
            return model.diarySource.isObsidian ? L.s("Obsidian 进行中", "Obsidian active") : L.s("macOS 备忘录进行中", "Apple Notes active")
        case .pipeline:
            let n = tab.stages?.count ?? 0
            if let bound = tab.boundFile {
                let name = (model.resolvedPipelineFilePath(for: tab) as NSString?)?.lastPathComponent
                    ?? (bound as NSString).lastPathComponent
                if tab.resolvedPipelineMode == .checklist {
                    return tab.isMonthlyTemplate
                        ? L.s("\(name) · 月度清单", "\(name) · Monthly")
                        : L.s("\(name) · 清单", "\(name) · Checklist")
                }
                return L.s("\(name) · \(n) 个阶段", "\(name) · \(n) stages")
            }
            return L.s("\(n) 个阶段", "\(n) stages")
        case .sections:
            let n = tab.sections?.count ?? 0
            return L.s("\(n) 个分段", "\(n) sections")
        case .done:
            let d = tab.days ?? model.obsidian.diaryDays
            return L.s("最近 \(d) 天", "Last \(d)d")
        case .jots:
            return tab.folderName
        case .thread:
            let n = tab.xAccounts?.count ?? 0
            return n > 0 ? L.s("\(n) 个 X 账号", "\(n) X account(s)") : L.s("仅草稿模式", "Draft-only")
        }
    }
}
