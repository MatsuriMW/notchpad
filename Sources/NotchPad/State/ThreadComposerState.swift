import AppKit
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Manages the persistent X/Twitter thread composer draft, media attachments, and two-step posting flow.
@MainActor
final class ThreadComposerState: ObservableObject {
    @Published var posts: [XThreadPostDraft]
    @Published var previewMode = false
    @Published var selectedAccountID: String
    @Published var sending = false
    @Published var statusNotice: (text: String, isError: Bool)?
    @Published var lastPostedURLs: [String] = []
    @Published var testingAccountID: String?
    @Published var accountTestNotice: [String: (text: String, isError: Bool)] = [:]
    @Published private(set) var credentialsPresent: [String: Bool] = [:]

    let backend: XPostBackend
    let demo: Bool
    private let draftCache: DiskSnapshotCache<XThreadDraft>
    let mediaDir: URL

    init(
        backend: XPostBackend,
        demo: Bool,
        draftFileURL: URL? = nil,
        mediaDirectory: URL? = nil
    ) {
        self.backend = backend
        self.demo = demo
        self.draftCache = DiskSnapshotCache(fileURL: draftFileURL ?? ConfigStore.dir.appendingPathComponent("thread-draft.json"))
        self.mediaDir = mediaDirectory ?? ConfigStore.dir.appendingPathComponent("thread-media", isDirectory: true)

        if demo {
            self.posts = DemoXApiBackend.sampleDraft()
            self.selectedAccountID = "demo-matsuri"
        } else if let loaded = draftCache.load()?.value, !loaded.posts.isEmpty {
            self.posts = loaded.posts
            self.selectedAccountID = loaded.selectedAccountID ?? ""
        } else {
            self.posts = [XThreadPostDraft()]
            self.selectedAccountID = ""
        }
    }

    var nonEmptyPosts: [XThreadPostDraft] {
        posts.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !$0.attachmentPaths.isEmpty
        }
    }

    func activeAccount(in spec: TabSpec) -> XAccountProfile? {
        let accounts = spec.xAccounts ?? []
        if let match = accounts.first(where: { $0.id == selectedAccountID }) {
            return match
        }
        if let defaultID = spec.defaultXAccountID,
           let match = accounts.first(where: { $0.id == defaultID }) {
            return match
        }
        return accounts.first
    }

    func credentials(for account: XAccountProfile?) -> XOAuth1Credentials {
        guard let account else { return XOAuth1Credentials() }
        if demo {
            return XOAuth1Credentials(consumerKey: "demo", consumerSecret: "demo", accessToken: "demo", accessTokenSecret: "demo")
        }
        return XKeychainStore.load(accountID: account.id)
    }

    func hasCompleteCredentials(for account: XAccountProfile?) -> Bool {
        credentials(for: account).isComplete
    }

    func hasCachedCredentials(for account: XAccountProfile?) -> Bool {
        guard let account else { return false }
        if demo { return true }
        return credentialsPresent[account.id] ?? false
    }

    func refreshCredentialCache(for accounts: [XAccountProfile]) {
        var next: [String: Bool] = [:]
        for account in accounts {
            next[account.id] = demo ? true : XKeychainStore.load(accountID: account.id).isComplete
        }
        if next != credentialsPresent {
            credentialsPresent = next
        }
    }

    func setCredentialPresent(_ present: Bool, for accountID: String) {
        guard !accountID.isEmpty else { return }
        if credentialsPresent[accountID] != present {
            credentialsPresent[accountID] = present
        }
    }

    func syncSelectedAccount(with spec: TabSpec) {
        let accounts = spec.xAccounts ?? []
        if !accounts.contains(where: { $0.id == selectedAccountID }) {
            selectedAccountID = activeAccount(in: spec)?.id ?? ""
        }
        refreshCredentialCache(for: accounts)
    }

    func updateText(at index: Int, _ newValue: String, limit: Int, autoSplit: Bool) {
        guard posts.indices.contains(index) else { return }
        statusNotice = nil

        // Triple-newline gesture splits into a new post, matching Thread Studio.
        if newValue.contains("\n\n\n") {
            let parts = newValue.components(separatedBy: "\n\n\n")
                .map { $0.trimmingCharacters(in: .newlines) }
            if parts.count > 1 {
                posts[index].text = parts[0]
                for (offset, extra) in parts.dropFirst().enumerated() {
                    posts.insert(XThreadPostDraft(text: extra), at: index + 1 + offset)
                }
                persistDraft()
                return
            }
        }

        if autoSplit {
            let analysis = XWeightedTextCounter.analyze(newValue, maxLength: limit)
            if analysis.weightedLength > limit && abs(newValue.count - posts[index].text.count) > 20 {
                let split = XWeightedTextCounter.splitIntoPosts(newValue, maxLength: limit)
                if split.count > 1 {
                    posts[index].text = split[0]
                    for (offset, extra) in split.dropFirst().enumerated() {
                        posts.insert(XThreadPostDraft(text: extra), at: index + 1 + offset)
                    }
                    persistDraft()
                    return
                }
            }
        }

        posts[index].text = newValue
        persistDraft()
    }

    func addPost(after index: Int? = nil) {
        let target = index.map { min(max($0 + 1, 0), posts.count) } ?? posts.count
        posts.insert(XThreadPostDraft(), at: target)
        persistDraft()
    }

    func removePost(at index: Int) {
        guard posts.indices.contains(index) else { return }
        let removedMedia = posts[index].attachmentPaths
        if posts.count == 1 {
            posts[0] = XThreadPostDraft()
        } else {
            posts.remove(at: index)
        }
        cleanupManagedMedia(removedMedia)
        persistDraft()
    }

    func movePost(at index: Int, by delta: Int) {
        let target = index + delta
        guard posts.indices.contains(index), posts.indices.contains(target) else { return }
        posts.swapAt(index, target)
        persistDraft()
    }

    func attachImages(at index: Int, urls: [URL]) {
        guard posts.indices.contains(index) else { return }
        let remaining = max(0, XWeightedTextCounter.maxMediaPerPost - posts[index].attachmentPaths.count)
        guard remaining > 0 else {
            statusNotice = (L.s("每条推文最多 4 张图片", "Up to 4 images per post"), true)
            return
        }
        let fm = FileManager.default
        try? fm.createDirectory(at: mediaDir, withIntermediateDirectories: true)
        var added = 0
        for url in urls.prefix(remaining) {
            let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension.lowercased()
            let dst = mediaDir.appendingPathComponent("\(UUID().uuidString.prefix(12)).\(ext)")
            if (try? fm.copyItem(at: url, to: dst)) != nil {
                posts[index].attachmentPaths.append(dst.path)
                added += 1
            } else if fm.fileExists(atPath: url.path) {
                posts[index].attachmentPaths.append(url.path)
                added += 1
            }
        }
        if added > 0 {
            persistDraft()
            statusNotice = nil
        }
    }

    func pasteImageFromClipboard(at index: Int) {
        guard posts.indices.contains(index) else { return }
        let pb = NSPasteboard.general
        if let img = NSImage(pasteboard: pb),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            let remaining = max(0, XWeightedTextCounter.maxMediaPerPost - posts[index].attachmentPaths.count)
            guard remaining > 0 else {
                statusNotice = (L.s("每条推文最多 4 张图片", "Up to 4 images per post"), true)
                return
            }
            let fm = FileManager.default
            try? fm.createDirectory(at: mediaDir, withIntermediateDirectories: true)
            let dst = mediaDir.appendingPathComponent("paste-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6)).png")
            do {
                try png.write(to: dst, options: .atomic)
                posts[index].attachmentPaths.append(dst.path)
                persistDraft()
                statusNotice = (L.s("已粘贴图片", "Image pasted"), false)
            } catch {
                statusNotice = (L.s("保存剪贴板图片失败", "Couldn't save clipboard image"), true)
            }
            return
        }
        statusNotice = (L.s("剪贴板里没有图片", "No image found in clipboard"), true)
    }

    func removeAttachment(postIndex: Int, attachmentIndex: Int) {
        guard posts.indices.contains(postIndex),
              posts[postIndex].attachmentPaths.indices.contains(attachmentIndex)
        else { return }
        let removed = posts[postIndex].attachmentPaths.remove(at: attachmentIndex)
        cleanupManagedMedia([removed])
        persistDraft()
    }

    func copyObsidianThread() {
        let md = XThreadDocument.formatAsObsidianThread(posts)
        guard !md.isEmpty else {
            statusNotice = (L.s("先写点内容再复制", "Write something before copying"), true)
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(md, forType: .string)
        statusNotice = (L.s("已复制 THREAD START/END 草稿", "Copied THREAD START/END draft"), false)
    }

    func clearDraft() {
        let removedMedia = posts.flatMap(\.attachmentPaths)
        lastPostedURLs = []
        statusNotice = nil
        posts = [XThreadPostDraft()]
        cleanupManagedMedia(removedMedia)
        persistDraft()
    }

    func persistDraft() {
        guard !demo else { return }
        draftCache.saveAsync(XThreadDraft(posts: posts, selectedAccountID: selectedAccountID.isEmpty ? nil : selectedAccountID))
    }
}
