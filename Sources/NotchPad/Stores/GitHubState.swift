import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// GitHub PR & Issue 领域状态：带本地磁盘快照缓存（启动秒显）和定时静默刷新。
@MainActor
final class GitHubState: ObservableObject {
    @Published var items: [GitHubItem] = []
    @Published private(set) var viewerLogin: String = ""
    @Published var state: SourceState = .idle
    @Published var updatedAt: Date?
    @Published var loading = false
    @Published var notice: String?

    var attentionCount: Int {
        items.filter(\.needsAttention).count
    }

    var externalPRCount: Int {
        items.filter(\.isExternalHumanPR).count
    }

    var isPanelExpanded: () -> Bool = { true }

    private let backend: GitHubBackend
    private let cache: DiskSnapshotCache<GitHubFetchResult>?
    private var lastLoad = Date.distantPast
    private var pollingTask: Task<Void, Never>?

    init(backend: GitHubBackend, demo: Bool, initialRepos: [String] = []) {
        self.backend = backend
        if demo {
            cache = nil
        } else {
            let store = DiskSnapshotCache<GitHubFetchResult>(fileURL: DiskSnapshotCache<GitHubFetchResult>.defaultURL(name: "github-snapshot"))
            cache = store
            if let cached = store.load() {
                viewerLogin = cached.value.viewerLogin
                let valid = GitHubGraphQL.filterByRepos(cached.value.items, repos: initialRepos)
                if !valid.isEmpty {
                    items = valid
                    updatedAt = cached.savedAt
                    state = .ready
                }
            }
        }
    }

    func startPolling(spec: TabSpec?, demo: Bool) {
        pollingTask?.cancel()
        pollingTask = nil
        let repos = spec?.repos ?? []
        if !items.isEmpty {
            items = GitHubGraphQL.filterByRepos(items, repos: repos)
        }
        guard let spec, !repos.isEmpty else { return }
        refresh(spec: spec, force: true)
        guard !demo else { return }
        let interval = max(60, spec.refreshInterval ?? 300)
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self else { break }
                guard self.isPanelExpanded() else { continue }
                self.refresh(spec: spec, force: true)
            }
        }
    }

    func refreshIfStale(spec: TabSpec?, maxAge: TimeInterval = 60) {
        guard Date().timeIntervalSince(lastLoad) > maxAge else { return }
        refresh(spec: spec, force: true)
    }

    func refresh(spec: TabSpec?, force: Bool = false) {
        guard let spec else { return }
        let repos = spec.repos ?? []
        guard !repos.isEmpty else {
            items = []
            state = .ready
            notice = nil
            return
        }
        guard !loading, force || Date().timeIntervalSince(lastLoad) > 15 else { return }
        loading = true
        lastLoad = Date()

        Task {
            let result = await backend.fetch(repos: repos, ghPath: spec.ghPath)
            loading = false
            switch result {
            case .success(let fetched):
                let now = Date()
                cache?.save(fetched, at: now)
                withAnimation(.easeOut(duration: 0.2)) {
                    items = fetched.items
                    viewerLogin = fetched.viewerLogin
                    state = .ready
                    updatedAt = now
                    notice = fetched.partialWarnings.isEmpty
                        ? nil
                        : L.s("部分仓库读取失败：\(fetched.partialWarnings.count) 个", "Some repos failed: \(fetched.partialWarnings.count)")
                }
            case .failure(let err):
                if items.isEmpty {
                    state = err.denied ? .denied : .failed(err.message)
                }
                notice = err.message
            }
        }
    }

    func open(_ item: GitHubItem, collapse: () -> Void) {
        guard let url = URL(string: item.url) else { return }
        collapse()
        NSWorkspace.shared.open(url)
    }

    func openRepo(_ repo: String, collapse: () -> Void) {
        guard let urlString = GitHubRepoRef(fullName: repo)?.htmlURL,
              let url = URL(string: urlString)
        else { return }
        collapse()
        NSWorkspace.shared.open(url)
    }
}
