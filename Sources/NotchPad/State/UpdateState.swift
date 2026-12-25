import AppKit
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Manages GitHub Release update checks, throttling, and dismissed release tags.
@MainActor
final class UpdateState: ObservableObject {
    enum Status: Equatable {
        case idle
        case checking
        case upToDate(checkedAt: Date)
        case available(ReleaseInfo)
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var dismissedTag: String?

    let currentVersionString: String
    let currentVersion: SemanticVersion?
    let repo: String

    private let backend: ReleaseUpdateBackend
    private let demo: Bool
    private let lastCheckKey = "update.lastCheckAt"
    private let dismissedTagKey = "update.dismissedTag"
    private let autoCheckInterval: TimeInterval = 12 * 3600

    init(
        backend: ReleaseUpdateBackend? = nil,
        repo: String = ReleaseUpdateParser.defaultRepo,
        demo: Bool = false
    ) {
        self.backend = backend ?? ReleaseUpdateStore()
        self.repo = repo
        self.demo = demo
        let rawVer = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.8.0"
        self.currentVersionString = rawVer
        self.currentVersion = SemanticVersion(rawVer)
        if !demo {
            self.dismissedTag = UserDefaults.standard.string(forKey: dismissedTagKey)
        }
    }

    var isChecking: Bool {
        if case .checking = status { return true }
        return false
    }

    var availableRelease: ReleaseInfo? {
        if case .available(let info) = status { return info }
        return nil
    }

    var hasUnseenUpdate: Bool {
        guard let info = availableRelease else { return false }
        return info.tagName != dismissedTag
    }

    func checkOnLaunchIfNeeded() {
        guard !demo else { return }
        if let last = UserDefaults.standard.object(forKey: lastCheckKey) as? Date,
           Date().timeIntervalSince(last) < autoCheckInterval {
            return
        }
        checkNow(userInitiated: false)
    }

    func checkNow(userInitiated: Bool) {
        guard !isChecking else { return }
        if demo {
            status = .upToDate(checkedAt: Date())
            return
        }
        status = .checking
        Task {
            let result = await backend.fetchLatestRelease(repo: repo, currentVersion: currentVersionString)
            switch result {
            case .success(let info):
                UserDefaults.standard.set(Date(), forKey: lastCheckKey)
                guard let currentVersion else {
                    status = userInitiated
                        ? .failed(L.s("无法解析当前版本号：\(currentVersionString)", "Unable to parse current version: \(currentVersionString)"))
                        : .idle
                    return
                }
                if ReleaseUpdateParser.isNewer(info.version, than: currentVersion) {
                    if userInitiated && dismissedTag == info.tagName {
                        dismissedTag = nil
                        UserDefaults.standard.removeObject(forKey: dismissedTagKey)
                    }
                    status = .available(info)
                } else {
                    status = .upToDate(checkedAt: Date())
                }
            case .failure(let err):
                status = userInitiated ? .failed(err.message) : .idle
            }
        }
    }

    func openReleasePage(collapse: () -> Void) {
        let url = availableRelease?.htmlURL ?? ReleaseUpdateParser.releasesPageURL(repo: repo)
        collapse()
        NSWorkspace.shared.open(url)
    }

    func dismissCurrentUpdate() {
        guard let tag = availableRelease?.tagName else { return }
        dismissedTag = tag
        if !demo {
            UserDefaults.standard.set(tag, forKey: dismissedTagKey)
        }
    }
}
