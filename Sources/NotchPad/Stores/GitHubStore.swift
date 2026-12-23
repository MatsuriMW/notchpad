import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 复用本机已登录的 `gh` CLI 凭证，单次 GraphQL 批量拉取配置里指定仓库的 Open PR & Issue。
@MainActor
final class GitHubStore: GitHubBackend {
    func fetch(repos: [String], ghPath: String?) async -> Result<GitHubFetchResult, BackendError> {
        let refs = repos.compactMap(GitHubRepoRef.init(fullName:))
        guard !refs.isEmpty else {
            return .success(GitHubFetchResult(items: [], viewerLogin: "", partialWarnings: []))
        }
        guard let ghBinary = Self.resolveGH(preferred: ghPath) else {
            return .failure(BackendError(message: L.s("找不到 gh CLI（请确认已安装并执行 gh auth login）", "gh CLI not found (install GitHub CLI and run gh auth login)")))
        }
        let query = GitHubGraphQL.buildQuery(repos: refs)
        let shellResult = await ShellRunner.run(
            executable: ghBinary,
            arguments: ["api", "graphql", "-f", "query=\(query)"],
            timeout: 25
        )

        switch shellResult {
        case .failure(.timedOut):
            return .failure(BackendError(message: L.s("GitHub 请求超时", "GitHub request timed out")))
        case .failure(.cancelled):
            return .failure(BackendError(message: L.s("GitHub 请求已取消", "GitHub request cancelled")))
        case .failure(.launchFailed(let msg)):
            return .failure(BackendError(message: msg))
        case .success(let res):
            let errText = res.stderrString
            // gh exits non-zero when GraphQL returns partial `errors`, even if `data` is usable.
            if !res.stdout.isEmpty {
                switch GitHubGraphQL.decodeResponse(res.stdout, repos: refs) {
                case .success(let fetched):
                    return .success(fetched)
                case .failure(let gqlErr):
                    if res.exitCode != 0 {
                        let msg = errText.isEmpty ? Self.describe(gqlErr) : errText
                        return .failure(BackendError(message: msg, denied: msg.localizedCaseInsensitiveContains("auth")))
                    }
                    return .failure(BackendError(message: Self.describe(gqlErr)))
                }
            }
            let fallback = errText.isEmpty ? L.s("gh 执行失败（退出码 \(res.exitCode)）", "gh failed (exit \(res.exitCode))") : errText
            let denied = fallback.localizedCaseInsensitiveContains("auth") || fallback.localizedCaseInsensitiveContains("login")
            return .failure(BackendError(message: fallback, denied: denied))
        }
    }

    nonisolated private static func resolveGH(preferred: String?) -> String? {
        let candidates = [preferred, "/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"].compactMap { $0 }
        let fm = FileManager.default
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    nonisolated private static func describe(_ error: GitHubGraphQLError) -> String {
        switch error {
        case .emptyResponse: return L.s("GitHub 返回空响应", "Empty response from GitHub")
        case .invalidJSON(let m): return L.s("解析 GitHub 响应失败：\(m)", "Failed to parse GitHub response: \(m)")
        case .apiErrors(let list): return list.prefix(2).joined(separator: "；")
        }
    }
}
