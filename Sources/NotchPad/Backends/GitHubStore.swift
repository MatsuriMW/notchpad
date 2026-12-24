import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 复用本机已登录的 `gh` CLI 凭证，通过 GraphQL 批量拉取指定仓库或整个账号下活跃仓库的 Open PR & Issue。
@MainActor
final class GitHubStore: GitHubBackend {
    private static let maxAccountPages = 6
    private static let accountPageSize = 50

    func fetch(config: GitHubTrackConfig, ghPath: String?) async -> Result<GitHubFetchResult, BackendError> {
        guard !config.isEmpty else {
            return .success(GitHubFetchResult(
                items: [],
                viewerLogin: "",
                partialWarnings: [],
                trackedRepoCount: 0,
                scope: config.scope
            ))
        }
        guard let ghBinary = Self.resolveGH(preferred: ghPath) else {
            return .failure(BackendError(message: L.s("找不到 gh CLI（请确认已安装并执行 gh auth login）", "gh CLI not found (install GitHub CLI and run gh auth login)")))
        }

        switch config.scope {
        case .repos:
            return await fetchExplicitRepos(refs: config.activeExtraRepoRefs, ghBinary: ghBinary)
        case .account:
            return await fetchAccountRepos(config: config, ghBinary: ghBinary)
        }
    }

    private func fetchExplicitRepos(refs: [GitHubRepoRef], ghBinary: String) async -> Result<GitHubFetchResult, BackendError> {
        let query = GitHubGraphQL.buildQuery(repos: refs)
        let res = await runGraphQL(query: query, ghBinary: ghBinary)
        switch res {
        case .failure(let err):
            return .failure(err)
        case .success(let output):
            let errText = output.stderrString
            // gh exits non-zero when GraphQL returns partial `errors`, even if `data` is usable.
            if !output.stdout.isEmpty {
                switch GitHubGraphQL.decodeResponse(output.stdout, repos: refs) {
                case .success(let fetched):
                    return .success(fetched)
                case .failure(let gqlErr):
                    return .failure(Self.mapDecodeFailure(gqlErr, exitCode: output.exitCode, stderr: errText))
                }
            }
            return .failure(Self.mapEmptyOutput(exitCode: output.exitCode, stderr: errText))
        }
    }

    private func fetchAccountRepos(config: GitHubTrackConfig, ghBinary: String) async -> Result<GitHubFetchResult, BackendError> {
        let extraRepos = config.activeExtraRepoRefs
        let excluded = config.excludedRepoKeys
        var pages: [GitHubAccountPage] = []
        var cursor: String?
        var truncated = false

        for pageIndex in 0..<Self.maxAccountPages {
            if Task.isCancelled {
                if pages.isEmpty {
                    return .failure(BackendError(message: L.s("GitHub 请求已取消", "GitHub request cancelled")))
                }
                break
            }

            let query = GitHubGraphQL.buildAccountPageQuery(
                extraRepos: pageIndex == 0 ? extraRepos : [],
                includeForks: config.includeForks,
                after: cursor,
                pageSize: Self.accountPageSize
            )
            let res = await runGraphQL(query: query, ghBinary: ghBinary)
            switch res {
            case .failure(let err):
                if pages.isEmpty {
                    return .failure(err)
                }
                pages.append(GitHubAccountPage(
                    viewerLogin: "",
                    items: [],
                    trackedRepoNames: [],
                    hasNextPage: false,
                    endCursor: nil,
                    partialWarnings: [err.message]
                ))
                return .success(GitHubGraphQL.mergeAccountPages(pages, truncated: false))
            case .success(let output):
                let errText = output.stderrString
                if output.stdout.isEmpty {
                    let err = Self.mapEmptyOutput(exitCode: output.exitCode, stderr: errText)
                    if pages.isEmpty { return .failure(err) }
                    pages.append(GitHubAccountPage(
                        viewerLogin: "",
                        items: [],
                        trackedRepoNames: [],
                        hasNextPage: false,
                        endCursor: nil,
                        partialWarnings: [err.message]
                    ))
                    return .success(GitHubGraphQL.mergeAccountPages(pages, truncated: false))
                }

                switch GitHubGraphQL.decodeAccountPage(
                    output.stdout,
                    extraRepos: pageIndex == 0 ? extraRepos : [],
                    includeForks: config.includeForks,
                    excludeRepos: excluded
                ) {
                case .success(let page):
                    pages.append(page)
                    guard page.hasNextPage, let nextCursor = page.endCursor else {
                        return .success(GitHubGraphQL.mergeAccountPages(pages, truncated: false))
                    }
                    cursor = nextCursor
                    if pageIndex == Self.maxAccountPages - 1 {
                        truncated = true
                    }
                case .failure(let gqlErr):
                    let err = Self.mapDecodeFailure(gqlErr, exitCode: output.exitCode, stderr: errText)
                    if pages.isEmpty { return .failure(err) }
                    pages.append(GitHubAccountPage(
                        viewerLogin: "",
                        items: [],
                        trackedRepoNames: [],
                        hasNextPage: false,
                        endCursor: nil,
                        partialWarnings: [err.message]
                    ))
                    return .success(GitHubGraphQL.mergeAccountPages(pages, truncated: false))
                }
            }
        }

        return .success(GitHubGraphQL.mergeAccountPages(pages, truncated: truncated))
    }

    private func runGraphQL(query: String, ghBinary: String) async -> Result<ShellResult, BackendError> {
        let shellResult = await ShellRunner.run(
            executable: ghBinary,
            arguments: ["api", "graphql", "-f", "query=\(query)"],
            timeout: 25
        )
        switch shellResult {
        case .success(let res):
            return .success(res)
        case .failure(.timedOut):
            return .failure(BackendError(message: L.s("GitHub 请求超时", "GitHub request timed out")))
        case .failure(.cancelled):
            return .failure(BackendError(message: L.s("GitHub 请求已取消", "GitHub request cancelled")))
        case .failure(.launchFailed(let msg)):
            return .failure(BackendError(message: msg))
        }
    }

    nonisolated private static func mapDecodeFailure(_ gqlErr: GitHubGraphQLError, exitCode: Int32, stderr: String) -> BackendError {
        if exitCode != 0 {
            let msg = stderr.isEmpty ? describe(gqlErr) : stderr
            return BackendError(message: msg, denied: isAuthError(msg))
        }
        return BackendError(message: describe(gqlErr))
    }

    nonisolated private static func mapEmptyOutput(exitCode: Int32, stderr: String) -> BackendError {
        let fallback = stderr.isEmpty ? L.s("gh 执行失败（退出码 \(exitCode)）", "gh failed (exit \(exitCode))") : stderr
        return BackendError(message: fallback, denied: isAuthError(fallback))
    }

    nonisolated private static func isAuthError(_ message: String) -> Bool {
        message.localizedCaseInsensitiveContains("auth") || message.localizedCaseInsensitiveContains("login")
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
