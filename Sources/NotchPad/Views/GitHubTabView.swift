import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - PR & Issue Tab：待处理快捷视图、按仓库筛选与可折叠分组

struct GitHubTabView: View {
    enum Filter: String, CaseIterable {
        case all, attention, pr, issue
    }

    private static let groupPrefKey = "githubGroupByRepo"

    let model: AppModel
    @ObservedObject var github: GitHubState
    let spec: TabSpec
    let index: Int

    @State private var filter: Filter = .all
    @State private var hideBots: Bool
    @State private var groupByRepo: Bool
    @State private var selectedRepo: String?
    @State private var collapsedRepos: Set<String> = []

    init(model: AppModel, github: GitHubState, spec: TabSpec, index: Int) {
        self.model = model
        self.github = github
        self.spec = spec
        self.index = index
        _hideBots = State(initialValue: spec.hideBots ?? false)
        let savedGroup = UserDefaults.standard.object(forKey: Self.groupPrefKey) as? Bool
        _groupByRepo = State(initialValue: savedGroup ?? true)
    }

    private var visibleBase: [GitHubItem] {
        hideBots ? github.items.filter { !$0.isBot } : github.items
    }

    private var scopedByFilter: [GitHubItem] {
        switch filter {
        case .all: return visibleBase
        case .attention: return visibleBase.filter(\.needsAttention)
        case .pr: return visibleBase.filter { $0.kind == .pr }
        case .issue: return visibleBase.filter { $0.kind == .issue }
        }
    }

    private var filtered: [GitHubItem] {
        guard let selectedRepo else { return scopedByFilter }
        return scopedByFilter.filter { $0.repo.lowercased() == selectedRepo.lowercased() }
    }

    var body: some View {
        let accent = model.accent(index)
        let track = spec.resolvedGitHubConfig
        let isAccountMode = track.scope == .account
        let configuredRepos = track.activeExtraRepoRefs.map(\.fullName)
        let attentionCount = visibleBase.filter(\.needsAttention).count
        let prCount = visibleBase.filter { $0.kind == .pr }.count
        let issueCount = visibleBase.filter { $0.kind == .issue }.count
        let allRepoGroups = GitHubGraphQL.groupByRepo(visibleBase, configuredRepos: configuredRepos)
        let displayGroups = GitHubGraphQL.groupByRepo(filtered, configuredRepos: configuredRepos)
        let trackedRepoCount = isAccountMode ? max(github.trackedRepoCount, allRepoGroups.count) : configuredRepos.count
        let emptyRepoCount = max(0, trackedRepoCount - allRepoGroups.count)

        VStack(spacing: 7) {
            HStack(spacing: 5) {
                pill(title: L.s("全部", "All"), count: visibleBase.count, on: filter == .all, accent: accent) { filter = .all }
                pill(
                    title: L.s("待处理", "Attention"),
                    count: attentionCount,
                    on: filter == .attention,
                    accent: Theme.amber,
                    showDot: attentionCount > 0 && filter != .attention
                ) { filter = .attention }
                pill(title: "PR", count: prCount, on: filter == .pr, accent: accent) { filter = .pr }
                pill(title: "Issue", count: issueCount, on: filter == .issue, accent: accent) { filter = .issue }

                Spacer()

                toggleChip(
                    title: L.s("按仓库", "Group"),
                    on: groupByRepo
                ) {
                    groupByRepo.toggle()
                    UserDefaults.standard.set(groupByRepo, forKey: Self.groupPrefKey)
                }

                toggleChip(
                    title: L.s("隐藏 Bot", "Hide bots"),
                    on: hideBots
                ) {
                    hideBots.toggle()
                }

                if let updated = github.updatedAt {
                    Text(relativeTime(updated))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.faint)
                        .monospacedDigit()
                }

                Button { github.refresh(spec: spec, force: true) } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(github.loading ? accent : Theme.dim)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("立即刷新 GitHub", "Refresh GitHub now"))
            }
            .padding(.horizontal, 4)

            if (trackedRepoCount >= 2 || selectedRepo != nil) && !allRepoGroups.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        repoPill(
                            title: L.s("全部仓库", "All repos"),
                            count: nil,
                            on: selectedRepo == nil,
                            hasAttention: false,
                            accent: accent
                        ) { selectedRepo = nil }

                        ForEach(allRepoGroups) { group in
                            let isSelected = selectedRepo?.lowercased() == group.id
                            repoPill(
                                title: group.displayName(viewerLogin: github.viewerLogin),
                                count: group.items.count,
                                on: isSelected,
                                hasAttention: group.attentionCount > 0 && !isSelected,
                                accent: accent,
                                helpText: L.s("左键筛选 · 右键直达仓库 \(group.repo)", "Click to filter · Right-click to open \(group.repo)"),
                                onRightClick: { github.openRepo(group.repo, collapse: model.collapse) }
                            ) {
                                selectedRepo = isSelected ? nil : group.repo
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                }
                .scrollIndicators(.never)
            }

            if let notice = github.notice, github.state == .ready {
                Text(notice)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.amber)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
            }

            if track.isEmpty {
                Hint(text: L.s("在设置里开启「整个账号」，或在 config.json 填入 repos: [\"owner/repo\"] 即可追踪。",
                               "Enable Whole Account in Settings or add repos: [\"owner/repo\"] in config.json."))
            } else if case .failed(let msg) = github.state, github.items.isEmpty {
                Hint(text: msg)
            } else if case .denied = github.state, github.items.isEmpty {
                Hint(text: L.s("gh 未登录或无权限，请在终端执行 gh auth login。",
                               "GitHub CLI is not authenticated. Run `gh auth login` in Terminal."))
            } else if github.state == .idle && github.loading {
                Hint(text: isAccountMode
                    ? L.s("正在读取账号下的全部活跃仓库…", "Checking all active repositories in your account…")
                    : L.s("正在读取 \(configuredRepos.count) 个仓库…", "Checking \(configuredRepos.count) repositories…"))
            } else if filtered.isEmpty {
                Hint(text: emptyHint(repoCount: trackedRepoCount, isAccountMode: isAccountMode))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if groupByRepo && selectedRepo == nil {
                            ForEach(displayGroups) { group in
                                let collapsed = collapsedRepos.contains(group.id)
                                repoGroupHeader(group: group, collapsed: collapsed, accent: accent)
                                if !collapsed {
                                    ForEach(group.items) { item in
                                        GitHubItemRow(item: item, accent: accent, showRepoPrefix: false, viewerLogin: github.viewerLogin) {
                                            github.open(item, collapse: model.collapse)
                                        }
                                        .padding(.leading, 8)
                                    }
                                }
                            }
                        } else {
                            ForEach(filtered) { item in
                                GitHubItemRow(item: item, accent: accent, showRepoPrefix: selectedRepo == nil, viewerLogin: github.viewerLogin) {
                                    github.open(item, collapse: model.collapse)
                                }
                            }
                        }

                        if filter == .all && selectedRepo == nil && emptyRepoCount > 0 {
                            Text(isAccountMode
                                ? L.s("账号下其余 \(emptyRepoCount) 个仓库暂无未关闭条目", "\(emptyRepoCount) other account repo(s) have no open items")
                                : L.s("其余 \(emptyRepoCount) 个追踪仓库暂无未关闭条目", "\(emptyRepoCount) other tracked repo(s) have no open items"))
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.faint)
                                .padding(.horizontal, 10)
                                .padding(.top, 8)
                                .padding(.bottom, 4)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .onChange(of: allRepoGroups.map(\.id)) { _, ids in
            if let selected = selectedRepo, !ids.contains(selected.lowercased()) {
                selectedRepo = nil
            }
        }
    }

    private func emptyHint(repoCount: Int, isAccountMode: Bool) -> String {
        if filter == .attention {
            return L.s("当前没有需要立即处理的 PR（外部 PR / 待审 / 冲突 / CI 失败）。",
                       "No PRs currently need attention (external / review / conflict / failing CI).")
        }
        if let selectedRepo {
            return L.s("\(selectedRepo) 在当前筛选下没有条目。", "No items match this filter in \(selectedRepo).")
        }
        if isAccountMode {
            return repoCount > 0
                ? L.s("账号下 \(repoCount) 个活跃仓库目前没有未关闭的条目。",
                      "No open items across \(repoCount) active account repositories.")
                : L.s("账号下目前没有未关闭的条目。", "No open items across your account.")
        }
        return L.s("追踪的 \(repoCount) 个仓库目前没有未关闭的条目。",
                   "No open items across \(repoCount) tracked repositories.")
    }

    private func repoGroupHeader(group: GitHubRepoGroup, collapsed: Bool, accent: Color) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.16)) {
                if collapsed {
                    collapsedRepos.remove(group.id)
                } else {
                    collapsedRepos.insert(group.id)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.faint)
                    .frame(width: 10)

                Text(group.displayName(viewerLogin: github.viewerLogin))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(group.attentionCount > 0 ? Theme.text : accent.opacity(0.9))

                Text(groupSummary(group))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.faint)
                    .monospacedDigit()

                if group.attentionCount > 0 {
                    Text(L.s("\(group.attentionCount) 待处理", "\(group.attentionCount) attention"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Theme.amber)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.amber.opacity(0.14)))
                }

                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.top, 7)
            .padding(.bottom, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(RightClickAction { github.openRepo(group.repo, collapse: model.collapse) })
        .help(L.s("左键折叠 · 右键直达仓库 \(group.repo)", "Click to collapse · Right-click to open \(group.repo)"))
    }

    private func groupSummary(_ group: GitHubRepoGroup) -> String {
        var parts: [String] = []
        if group.prCount > 0 { parts.append("\(group.prCount) PR") }
        if group.issueCount > 0 { parts.append("\(group.issueCount) Issue") }
        return parts.joined(separator: " · ")
    }

    private func pill(title: String, count: Int, on: Bool, accent: Color, showDot: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if showDot {
                    Circle().fill(Theme.amber).frame(width: 5, height: 5)
                }
                Text(title)
                Text("\(count)")
                    .monospacedDigit()
                    .foregroundStyle(on ? Color.black.opacity(0.75) : (showDot ? Theme.amber : Theme.dim.opacity(0.75)))
            }
            .font(.system(size: 11, weight: on ? .semibold : .regular))
            .foregroundStyle(on ? Color.black : Theme.dim)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(on ? accent : Theme.field))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func toggleChip(title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Color.black : Theme.dim)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(on ? Theme.dim : Theme.field))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func repoPill(
        title: String,
        count: Int?,
        on: Bool,
        hasAttention: Bool,
        accent: Color,
        helpText: String? = nil,
        onRightClick: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) -> some View {
        let base = Button(action: action) {
            HStack(spacing: 4) {
                if hasAttention {
                    Circle().fill(Theme.amber).frame(width: 4.5, height: 4.5)
                }
                Text(title)
                    .lineLimit(1)
                if let count {
                    Text("\(count)")
                        .monospacedDigit()
                        .opacity(on ? 0.78 : 0.6)
                }
            }
            .font(.system(size: 10, weight: on ? .semibold : .regular, design: count == nil ? .default : .monospaced))
            .foregroundStyle(on ? Color.black : Theme.dim)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(on ? accent.opacity(0.9) : Theme.field.opacity(0.85)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)

        if let onRightClick {
            base
                .background(RightClickAction(action: onRightClick))
                .help(helpText ?? "")
        } else {
            base
        }
    }

    private func relativeTime(_ date: Date) -> String {
        let sec = Int(max(0, Date().timeIntervalSince(date)))
        if sec < 60 { return L.s("刚刚", "now") }
        let min = sec / 60
        if min < 60 { return L.s("\(min)m 前", "\(min)m") }
        let hr = min / 60
        if hr < 24 { return L.s("\(hr)h 前", "\(hr)h") }
        return L.s("\(hr / 24)d 前", "\(hr / 24)d")
    }
}

struct GitHubItemRow: View {
    let item: GitHubItem
    let accent: Color
    var showRepoPrefix = true
    var viewerLogin = ""
    let onOpen: () -> Void

    @State private var hover = false

    private var highlightAttention: Bool {
        item.isExternalHumanPR || item.hasFailingCI || item.hasMergeConflict || (item.kind == .pr && !item.isBot && item.reviewDecision == .changesRequested)
    }

    private var badgeColor: Color {
        if item.hasFailingCI || item.hasMergeConflict || item.reviewDecision == .changesRequested {
            return Theme.pink
        }
        return Theme.amber
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: item.kind == .pr ? "arrow.triangle.pull" : "circle.inset.filled")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(item.kind == .pr ? (item.isDraft ? Theme.dim : (item.hasFailingCI || item.hasMergeConflict ? Theme.pink : Theme.green)) : accent)
                    .frame(width: 16)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        if item.isExternalHumanPR {
                            Text(L.s("外部 PR", "External"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Color.black)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Theme.amber))
                        } else if item.isBot {
                            Text("bot")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Theme.dim)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Theme.field))
                        }
                        if item.isDraft {
                            Text("Draft")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Theme.faint)
                        }
                        Text(item.title)
                            .font(.system(size: 12.5, weight: highlightAttention ? .medium : .regular))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    HStack(spacing: 6) {
                        Text(showRepoPrefix ? "\(item.displayRepo(viewerLogin: viewerLogin)) #\(item.number)" : "#\(item.number)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(accent.opacity(0.85))
                        Text("@\(item.author)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.dim)

                        if item.kind == .pr {
                            ciBadge
                            if item.hasMergeConflict {
                                statusTag(L.s("冲突", "Conflict"), color: Theme.pink)
                            }
                            reviewBadge
                        }

                        ForEach(Array(item.labels.prefix(2)), id: \.self) { label in
                            Text(label)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(Theme.dim)
                                .lineLimit(1)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 0.5)
                                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.field))
                        }

                        if item.commentCount > 0 {
                            HStack(spacing: 2) {
                                Image(systemName: "bubble.right")
                                    .font(.system(size: 9))
                                Text("\(item.commentCount)")
                                    .monospacedDigit()
                            }
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.faint)
                        }

                        Spacer(minLength: 4)
                        Text(updatedLabel(item.updatedAt))
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.faint)
                            .monospacedDigit()
                    }
                }
            }
            .padding(.vertical, 5.5)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hover ? Theme.hover : (highlightAttention ? badgeColor.opacity(0.05) : .clear))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(badgeColor.opacity(highlightAttention ? 0.22 : 0), lineWidth: 1)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(RightClickAction(action: onOpen))
        .onHover { hover = $0 }
        .help("\(item.url)\n\(L.s("左键或右键直达原链接", "Click or right-click to open on GitHub"))")
    }

    @ViewBuilder
    private var ciBadge: some View {
        switch item.ciState {
        case .failure:
            statusTag(L.s("CI 失败", "CI failed"), color: Theme.pink)
        case .pending:
            Circle().fill(Theme.amber).frame(width: 6, height: 6)
        case .success:
            Circle().fill(Theme.green).frame(width: 6, height: 6)
        case .neutral:
            EmptyView()
        }
    }

    @ViewBuilder
    private var reviewBadge: some View {
        if item.isDraft {
            EmptyView()
        } else if item.reviewDecision == .changesRequested {
            statusTag(L.s("需修改", "Changes req."), color: Theme.pink)
        } else if item.reviewRequestedForViewer || item.reviewDecision == .reviewRequired {
            statusTag(L.s("待审", "Needs review"), color: Theme.amber)
        } else if item.reviewDecision == .approved {
            statusTag(L.s("已批准", "Approved"), color: Theme.green, soft: true)
        }
    }

    private func statusTag(_ text: String, color: Color, soft: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(soft ? color.opacity(0.85) : color)
            .padding(.horizontal, 4.5)
            .padding(.vertical, 0.5)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(color.opacity(soft ? 0.10 : 0.15)))
            .lineLimit(1)
    }

    private func updatedLabel(_ date: Date) -> String {
        let sec = Int(max(0, Date().timeIntervalSince(date)))
        if sec < 3600 { return "\(max(1, sec / 60))m" }
        let hr = sec / 3600
        if hr < 24 { return "\(hr)h" }
        return "\(hr / 24)d"
    }
}
