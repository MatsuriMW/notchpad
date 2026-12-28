import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

enum GitHubFilter: String, CaseIterable {
    case all, attention, pr, issue, handledToday
}

/// GitHub PR & Issue 领域状态：带本地磁盘快照缓存（启动秒显）和定时静默刷新。
@MainActor
final class GitHubState: ObservableObject {
    @Published var filter: GitHubFilter = .all
    @Published var hideBots: Bool
    @Published var selectedRepo: String?
    @Published var items: [GitHubItem] = []
    @Published private(set) var viewerLogin: String = ""
    @Published private(set) var trackedRepoCount: Int = 0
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
    private var fetchTask: Task<Void, Never>?
    private var refreshGeneration = 0

    init(backend: GitHubBackend, demo: Bool, initialConfig: GitHubTrackConfig = GitHubTrackConfig(), initialHideBots: Bool = false) {
        self.backend = backend
        self.hideBots = initialHideBots
        if demo {
            cache = nil
        } else {
            let store = DiskSnapshotCache<GitHubFetchResult>(fileURL: DiskSnapshotCache<GitHubFetchResult>.defaultURL(name: "github-snapshot"))
            cache = store
            if let cached = store.load() {
                viewerLogin = cached.value.viewerLogin
                trackedRepoCount = cached.value.scope == initialConfig.scope
                    ? (cached.value.trackedRepoCount ?? (initialConfig.scope == .repos ? initialConfig.activeExtraRepoRefs.count : 0))
                    : (initialConfig.scope == .repos ? initialConfig.activeExtraRepoRefs.count : 0)
                let valid = GitHubGraphQL.pruneStaleClosedPRs(
                    GitHubGraphQL.filterItems(cached.value.items, config: initialConfig)
                )
                if !valid.isEmpty || (initialConfig.scope == .account && cached.value.scope == .account) {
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
        fetchTask?.cancel()
        fetchTask = nil
        refreshGeneration += 1
        loading = false

        let track = spec?.resolvedGitHubConfig ?? GitHubTrackConfig()
        hideBots = spec?.hideBots ?? false
        if !items.isEmpty {
            items = GitHubGraphQL.filterItems(items, config: track)
        }
        guard let spec, !track.isEmpty else {
            items = []
            trackedRepoCount = 0
            state = .ready
            notice = nil
            return
        }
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
        let track = spec.resolvedGitHubConfig
        guard !track.isEmpty else {
            fetchTask?.cancel()
            fetchTask = nil
            refreshGeneration += 1
            loading = false
            items = []
            trackedRepoCount = 0
            state = .ready
            notice = nil
            return
        }
        if force {
            fetchTask?.cancel()
            fetchTask = nil
        } else {
            guard !loading, Date().timeIntervalSince(lastLoad) > 15 else { return }
        }
        refreshGeneration += 1
        let gen = refreshGeneration
        loading = true
        lastLoad = Date()

        fetchTask = Task { [weak self] in
            guard let self else { return }
            let result = await self.backend.fetch(config: track, ghPath: spec.ghPath)
            guard !Task.isCancelled, gen == self.refreshGeneration else { return }
            self.loading = false
            self.fetchTask = nil
            switch result {
            case .success(let fetched):
                let now = Date()
                let prunedItems = GitHubGraphQL.pruneStaleClosedPRs(fetched.items, referenceDate: now)
                let prunedResult = GitHubFetchResult(
                    items: prunedItems,
                    viewerLogin: fetched.viewerLogin,
                    partialWarnings: fetched.partialWarnings,
                    trackedRepoCount: fetched.trackedRepoCount,
                    scope: fetched.scope
                )
                self.cache?.saveAsync(prunedResult, at: now)
                withAnimation(.easeOut(duration: 0.2)) {
                    self.items = prunedItems
                    self.viewerLogin = fetched.viewerLogin
                    self.trackedRepoCount = fetched.trackedRepoCount
                        ?? (track.scope == .repos ? track.activeExtraRepoRefs.count : 0)
                    self.state = .ready
                    self.updatedAt = now
                    self.notice = fetched.partialWarnings.isEmpty
                        ? nil
                        : L.s("部分仓库未完整读取：\(fetched.partialWarnings.count) 项", "Partial GitHub warnings: \(fetched.partialWarnings.count)")
                }
            case .failure(let err):
                if self.items.isEmpty {
                    self.state = err.denied ? .denied : .failed(err.message)
                }
                self.notice = err.message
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
