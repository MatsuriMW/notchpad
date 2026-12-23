import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - PR & Issue Tab：追踪 config.json 中指定 GitHub 仓库的 Open PR / Issue

struct GitHubTabView: View {
    enum Filter: String, CaseIterable {
        case all, pr, issue
    }

    let model: AppModel
    @ObservedObject var github: GitHubState
    let spec: TabSpec
    let index: Int

    @State private var filter: Filter = .all
    @State private var hideBots: Bool

    init(model: AppModel, github: GitHubState, spec: TabSpec, index: Int) {
        self.model = model
        self.github = github
        self.spec = spec
        self.index = index
        _hideBots = State(initialValue: spec.hideBots ?? false)
    }

    private var visibleBase: [GitHubItem] {
        hideBots ? github.items.filter { !$0.isBot } : github.items
    }

    private var filtered: [GitHubItem] {
        switch filter {
        case .all: return visibleBase
        case .pr: return visibleBase.filter { $0.kind == .pr }
        case .issue: return visibleBase.filter { $0.kind == .issue }
        }
    }

    var body: some View {
        let accent = model.accent(index)
        let repos = spec.repos ?? []
        let prCount = visibleBase.filter { $0.kind == .pr }.count
        let issueCount = visibleBase.filter { $0.kind == .issue }.count

        VStack(spacing: 8) {
            HStack(spacing: 6) {
                pill(title: L.s("全部", "All"), count: visibleBase.count, on: filter == .all, accent: accent) { filter = .all }
                pill(title: "PR", count: prCount, on: filter == .pr, accent: accent) { filter = .pr }
                pill(title: "Issue", count: issueCount, on: filter == .issue, accent: accent) { filter = .issue }

                Spacer()

                Button { hideBots.toggle() } label: {
                    Text(L.s("隐藏 Bot", "Hide bots"))
                        .font(.system(size: 10.5, weight: hideBots ? .semibold : .regular))
                        .foregroundStyle(hideBots ? Color.black : Theme.dim)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(hideBots ? Theme.dim : Theme.field))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)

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

            if let notice = github.notice, github.state == .ready {
                Text(notice)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.amber)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
            }

            if repos.isEmpty {
                Hint(text: L.s("在 config.json 的 PR & Issue tab 里填入 repos: [\"owner/repo\"] 即可追踪。",
                               "Add repos: [\"owner/repo\"] to this tab in config.json to track PRs & issues."))
            } else if case .failed(let msg) = github.state, github.items.isEmpty {
                Hint(text: msg)
            } else if case .denied = github.state, github.items.isEmpty {
                Hint(text: L.s("gh 未登录或无权限，请在终端执行 gh auth login。",
                               "GitHub CLI is not authenticated. Run `gh auth login` in Terminal."))
            } else if github.state == .idle && github.loading {
                Hint(text: L.s("正在读取 \(repos.count) 个仓库…", "Checking \(repos.count) repositories…"))
            } else if filtered.isEmpty {
                Hint(text: L.s("追踪的 \(repos.count) 个仓库目前没有未关闭的条目。",
                               "No open items across \(repos.count) tracked repositories."))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(filtered) { item in
                            GitHubItemRow(item: item, accent: accent) {
                                github.open(item, collapse: model.collapse)
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
    }

    private func pill(title: String, count: Int, on: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                Text("\(count)")
                    .monospacedDigit()
                    .opacity(on ? 0.75 : 0.6)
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
    let onOpen: () -> Void

    @State private var hover = false

    private var isExternalHumanPR: Bool {
        item.kind == .pr && item.isExternal && !item.isBot
    }

    private var ciColor: Color? {
        switch item.ciState {
        case .success: return Theme.green
        case .failure: return Theme.pink
        case .pending: return Theme.amber
        case .neutral: return nil
        }
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: item.kind == .pr ? "arrow.triangle.pull" : "circle.inset.filled")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(item.kind == .pr ? (item.isDraft ? Theme.dim : Theme.green) : accent)
                    .frame(width: 16)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        if isExternalHumanPR {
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
                            .font(.system(size: 12.5, weight: isExternalHumanPR ? .medium : .regular))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    HStack(spacing: 8) {
                        Text("\(item.shortRepo) #\(item.number)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(accent.opacity(0.85))
                        Text("@\(item.author)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.dim)
                        if let ciColor {
                            Circle().fill(ciColor).frame(width: 6, height: 6)
                        }
                        if item.commentCount > 0 {
                            HStack(spacing: 2) {
                                Image(systemName: "bubble.right")
                                    .font(.system(size: 9))
                                Text("\(item.commentCount)")
                                    .monospacedDigit()
                            }
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.faint)
                        }
                        Spacer()
                        Text(updatedLabel(item.updatedAt))
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.faint)
                            .monospacedDigit()
                    }
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hover ? Theme.hover : (isExternalHumanPR ? Theme.amber.opacity(0.06) : .clear))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Theme.amber.opacity(isExternalHumanPR ? 0.25 : 0), lineWidth: 1)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(item.url)
    }

    private func updatedLabel(_ date: Date) -> String {
        let sec = Int(max(0, Date().timeIntervalSince(date)))
        if sec < 3600 { return L.s("\(max(1, sec / 60))m", "\(max(1, sec / 60))m") }
        let hr = sec / 3600
        if hr < 24 { return L.s("\(hr)h", "\(hr)h") }
        return L.s("\(hr / 24)d", "\(hr / 24)d")
    }
}
