import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

@MainActor
final class DemoGitHub: GitHubBackend {
    func fetch(config: GitHubTrackConfig, ghPath: String?) async -> Result<GitHubFetchResult, BackendError> {
        let now = Date()
        let items = [
            GitHubItem(
                id: "ext-1", repo: "MatsuriMW/roam-backlinks", kind: .pr, number: 3,
                title: "Keep scroll position after closing an inline backlink editor",
                url: "https://github.com/MatsuriMW/roam-backlinks", author: "jasonjckn",
                isExternal: true, isBot: false, isDraft: false, ciState: .success,
                commentCount: 2, createdAt: now.addingTimeInterval(-3600 * 6), updatedAt: now.addingTimeInterval(-1800),
                labels: ["bug"], reviewDecision: .reviewRequired, mergeable: .mergeable, reviewRequestedForViewer: true
            ),
            GitHubItem(
                id: "own-fail", repo: "MatsuriMW/goblin-translator", kind: .pr, number: 1,
                title: "fix: harden `WikiLinkParser.swift` and `config.json` loading",
                url: "https://github.com/MatsuriMW/goblin-translator/pull/1", author: "MatsuriMW",
                isExternal: false, isBot: false, isDraft: false, ciState: .failure,
                commentCount: 1, createdAt: now.addingTimeInterval(-900), updatedAt: now.addingTimeInterval(-600),
                labels: ["refactor", "ci"], reviewDecision: .approved, mergeable: .mergeable
            ),
            GitHubItem(
                id: "own-conflict", repo: "MatsuriMW/thread-studio", kind: .pr, number: 15,
                title: "feat: 同步导出长图时保留引用块样式",
                url: "https://github.com/MatsuriMW/thread-studio", author: "MatsuriMW",
                isExternal: false, isBot: false, isDraft: false, ciState: .success,
                commentCount: 3, createdAt: now.addingTimeInterval(-7200), updatedAt: now.addingTimeInterval(-2400),
                labels: ["enhancement"], reviewDecision: .changesRequested, mergeable: .conflicting
            ),
            GitHubItem(
                id: "bot-1", repo: "MatsuriMW/thread-studio", kind: .pr, number: 14,
                title: "build(deps-dev): bump vitest from 5.1.2 to 5.1.3",
                url: "https://github.com/MatsuriMW/thread-studio", author: "dependabot",
                isExternal: true, isBot: true, isDraft: false, ciState: .pending,
                commentCount: 0, createdAt: now.addingTimeInterval(-3600 * 12), updatedAt: now.addingTimeInterval(-3600 * 4),
                labels: ["dependencies"]
            ),
            GitHubItem(
                id: "iss-1", repo: "MatsuriMW/obsidian-agent-deck", kind: .issue, number: 20,
                title: "[M1] 记忆 MCP 真机工况验收与体验打磨",
                url: "https://github.com/MatsuriMW/obsidian-agent-deck/issues/20", author: "MatsuriMW",
                isExternal: false, isBot: false, isDraft: false, ciState: .neutral,
                commentCount: 0, createdAt: now.addingTimeInterval(-86400 * 2), updatedAt: now.addingTimeInterval(-3600 * 8),
                labels: ["enhancement", "area: memory"]
            ),
            GitHubItem(
                id: "iss-2", repo: "MatsuriMW/obsidian-agent-deck", kind: .issue, number: 17,
                title: "[Track W] Windows 真机 Obsidian GUI 与客户端全链路验收",
                url: "https://github.com/MatsuriMW/obsidian-agent-deck/issues/17", author: "MatsuriMW",
                isExternal: false, isBot: false, isDraft: false, ciState: .neutral,
                commentCount: 1, createdAt: now.addingTimeInterval(-86400 * 3), updatedAt: now.addingTimeInterval(-3600 * 12),
                labels: ["help wanted", "platform: windows"]
            ),
            GitHubItem(
                id: "iss-3", repo: "Jianing1117/notchpad", kind: .issue, number: 2,
                title: "Support custom panel width for 4+ tabs on notched MacBooks",
                url: "https://github.com/Jianing1117/notchpad", author: "reviewer",
                isExternal: true, isBot: false, isDraft: false, ciState: .neutral,
                commentCount: 4, createdAt: now.addingTimeInterval(-86400 * 2), updatedAt: now.addingTimeInterval(-3600 * 10),
                labels: ["enhancement"]
            ),
            GitHubItem(
                id: "done-merged-1", repo: "MatsuriMW/notchpad", kind: .pr, number: 14,
                title: "feat: 落地 Antigravity 仓库级默认 verify 闭环与快照清单",
                url: "https://github.com/MatsuriMW/notchpad/pull/14", author: "MatsuriMW",
                isExternal: false, isBot: false, isDraft: false, ciState: .success,
                commentCount: 0, createdAt: now.addingTimeInterval(-1800), updatedAt: now.addingTimeInterval(-300),
                labels: ["chore"], state: .merged, handledAt: now.addingTimeInterval(-300), mergedBy: "MatsuriMW"
            ),
            GitHubItem(
                id: "done-closed-1", repo: "MatsuriMW/notchpad", kind: .pr, number: 12,
                title: "feat: 适度降低界面饱和度、兼容旧版配色并补齐色板静态门禁",
                url: "https://github.com/MatsuriMW/notchpad/pull/12", author: "MatsuriMW",
                isExternal: false, isBot: false, isDraft: false, ciState: .neutral,
                commentCount: 1, createdAt: now.addingTimeInterval(-3600 * 2), updatedAt: now.addingTimeInterval(-900),
                labels: ["theme"], state: .closed, handledAt: now.addingTimeInterval(-900)
            ),
        ]
        let filtered = GitHubGraphQL.filterItems(items, config: config)
        return .success(GitHubFetchResult(
            items: filtered,
            viewerLogin: "MatsuriMW",
            partialWarnings: [],
            trackedRepoCount: config.scope == .account ? 42 : config.activeExtraRepoRefs.count,
            scope: config.scope
        ))
    }
}
