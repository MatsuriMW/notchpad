import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Settings card for configuring GitHub repository tracking scope.
struct SettingsGitHubCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var github: GitHubState

    var body: some View {
        let rawIdx = model.githubRawTabIndex
        let ghTab = rawIdx.map { model.config.tabs[$0] }
        let track = ghTab?.resolvedGitHubConfig ?? GitHubTrackConfig()
        let isAccount = track.scope == .account
        let extraCount = track.activeExtraRepoRefs.count
        let excludeCount = track.excludedRepoKeys.count

        SettingsCard(title: L.s("GitHub 追踪范围", "GitHub Tracking Scope"), icon: "arrow.triangle.branch") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(L.s("追踪范围", "Scope"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.text.opacity(0.9))
                    Spacer()
                    scopePill(title: L.s("整个账号", "Whole account"), selected: isAccount) {
                        model.setGitHubScope(.account)
                    }
                    scopePill(title: L.s("指定仓库", "Selected repos"), selected: !isAccount) {
                        model.setGitHubScope(.repos)
                    }
                }

                Divider().overlay(Theme.hairline)

                if isAccount {
                    HStack(spacing: 8) {
                        Text(L.s("包含 Fork 仓库", "Include forked repos"))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.text.opacity(0.9))
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { track.includeForks },
                            set: { model.setGitHubIncludeForks($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    }

                    Text(githubAccountCaption(extraCount: extraCount, excludeCount: excludeCount))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.faint)
                } else {
                    Text(L.s(
                        "当前按 config.json 中指定的 \(extraCount) 个仓库追踪；切换到「整个账号」可自动涵盖名下全部未归档仓库。",
                        "Tracking \(extraCount) explicit repo(s) from config.json. Switch to Whole account to include all active repositories automatically."
                    ))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.faint)
                }
            }
        }
    }

    private func scopePill(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.black : Theme.dim)
                .padding(.horizontal, 9)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(selected ? Theme.cyan : Theme.field))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func githubAccountCaption(extraCount: Int, excludeCount: Int) -> String {
        var parts: [String] = []
        if !github.viewerLogin.isEmpty {
            parts.append("@\(github.viewerLogin)")
        }
        if github.trackedRepoCount > 0 {
            parts.append(L.s("当前追踪 \(github.trackedRepoCount) 个仓库", "Tracking \(github.trackedRepoCount) repo(s)"))
        } else {
            parts.append(L.s("自动追踪名下全部未归档仓库", "Tracks all active repositories in your account"))
        }
        if extraCount > 0 {
            parts.append(L.s("含 \(extraCount) 个外部仓库", "\(extraCount) external"))
        }
        if excludeCount > 0 {
            parts.append(L.s("排除 \(excludeCount) 个", "\(excludeCount) excluded"))
        }
        parts.append(L.s("新建仓库会自动纳入", "new repos are picked up automatically"))
        return parts.joined(separator: " · ")
    }
}
