import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - PR & Issue Tab：待处理快捷视图、今天处理完的 PR、按仓库筛选与可折叠分组

struct GitHubTabView: View {
    private static let groupPrefKey = "githubGroupByRepo"

    let model: AppModel
    @ObservedObject var github: GitHubState
    @ObservedObject var search: SearchState
    let spec: TabSpec
    let index: Int

    @State private var hideBots: Bool
    @State private var groupByRepo: Bool
    @State private var selectedRepo: String?
    @State private var collapsedRepos: Set<String> = []

    private var filter: GitHubFilter { github.filter }

    init(model: AppModel, github: GitHubState, search: SearchState, spec: TabSpec, index: Int) {
        self.model = model
        self.github = github
        self.search = search
        self.spec = spec
        self.index = index
        _hideBots = State(initialValue: spec.hideBots ?? false)
        let savedGroup = UserDefaults.standard.object(forKey: Self.groupPrefKey) as? Bool
        _groupByRepo = State(initialValue: savedGroup ?? true)
    }

    private var visibleBase: [GitHubItem] {
        hideBots ? github.items.filter { !$0.isBot } : github.items
    }

    private var openBase: [GitHubItem] {
        GitHubGraphQL.openItems(visibleBase)
    }

    private var handledTodayBase: [GitHubItem] {
        GitHubGraphQL.handledPRsToday(visibleBase, dayBoundary: model.diaryDayBoundary)
    }

    private var scopedByFilter: [GitHubItem] {
        switch filter {
        case .all: return openBase
        case .attention: return openBase.filter(\.needsAttention)
        case .pr: return openBase.filter { $0.kind == .pr }
        case .issue: return openBase.filter { $0.kind == .issue }
        case .handledToday: return handledTodayBase
        }
    }

    private var filtered: [GitHubItem] {
        let query = search.activeQuery
        let byRepo: [GitHubItem]
        if let selectedRepo {
            byRepo = scopedByFilter.filter { $0.repo.lowercased() == selectedRepo.lowercased() }
        } else {
            byRepo = scopedByFilter
        }
        guard !query.isEmpty else { return byRepo }
        return byRepo.filter { SearchMatcher.matches(github: $0, query: query) }
    }

    var body: some View {
        let accent = model.accent(index)
        let track = spec.resolvedGitHubConfig
        let isAccountMode = track.scope == .account
        let configuredRepos = track.activeExtraRepoRefs.map(\.fullName)
        let openItems = openBase
        let handledToday = handledTodayBase
        let attentionCount = openItems.filter(\.needsAttention).count
        let prCount = openItems.filter { $0.kind == .pr }.count
        let issueCount = openItems.filter { $0.kind == .issue }.count
        let activeScopeItems = (filter == .handledToday) ? handledToday : openItems
        let allRepoGroups = GitHubGraphQL.groupByRepo(activeScopeItems, configuredRepos: configuredRepos)
        let openRepoGroups = GitHubGraphQL.groupByRepo(openItems, configuredRepos: configuredRepos)
        let displayGroups = GitHubGraphQL.groupByRepo(filtered, configuredRepos: configuredRepos)
        let trackedRepoCount = isAccountMode ? max(github.trackedRepoCount, openRepoGroups.count) : configuredRepos.count
        let emptyRepoCount = max(0, trackedRepoCount - openRepoGroups.count)

        VStack(spacing: 7) {
            HStack(spacing: 5) {
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        pill(title: L.s("全部", "All"), count: openItems.count, on: filter == .all, accent: accent) { github.filter = .all }
                        pill(
                            title: L.s("待处理", "Attention"),
                            count: attentionCount,
                            on: filter == .attention,
                            accent: Theme.amber,
                            showDot: attentionCount > 0 && filter != .attention
                        ) { github.filter = .attention }
                        pill(title: "PR", count: prCount, on: filter == .pr, accent: accent) { github.filter = .pr }
                        pill(title: "Issue", count: issueCount, on: filter == .issue, accent: accent) { github.filter = .issue }
                        pill(
                            title: L.s("今天处理完的 PR", "Done Today"),
                            count: handledToday.count,
                            on: filter == .handledToday,
                            accent: Theme.green
                        ) { github.filter = .handledToday }
                    }
                }
                .scrollIndicators(.never)

                Spacer(minLength: 4)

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
                        .lineLimit(1)
                        .fixedSize()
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
                if search.isActive {
                    SearchEmptyState(model: model, search: search, accent: accent)
                } else {
                    Hint(text: emptyHint(repoCount: trackedRepoCount, isAccountMode: isAccountMode))
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if groupByRepo && selectedRepo == nil {
                            ForEach(displayGroups) { group in
                                let collapsed = !search.isActive && collapsedRepos.contains(group.id)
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
        if filter == .handledToday {
            let boundary = model.diaryDayBoundary
            if boundary.isCustom {
                return L.s("今天（\(boundary.formatted) 起）还没有已合并或已关闭的 PR。",
                           "No merged or closed PRs since \(boundary.formatted) today.")
            }
            return L.s("今天还没有已合并或已关闭的 PR。", "No merged or closed PRs today.")
        }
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
                    .lineLimit(1)
                Text("\(count)")
                    .monospacedDigit()
                    .foregroundStyle(on ? Color.black.opacity(0.75) : (showDot ? Theme.amber : Theme.dim.opacity(0.75)))
            }
            .font(.system(size: 11, weight: on ? .semibold : .regular))
            .foregroundStyle(on ? Color.black : Theme.dim)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(on ? accent : Theme.field))
            .fixedSize()
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func toggleChip(title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Color.black : Theme.dim)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(on ? Theme.dim : Theme.field))
                .fixedSize()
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
