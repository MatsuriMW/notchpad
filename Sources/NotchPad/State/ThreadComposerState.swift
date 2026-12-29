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
    @Published var confirmingSend = false
    @Published var statusNotice: (text: String, isError: Bool)?
    @Published var lastPostedURLs: [String] = []
    @Published var testingAccountID: String?
    @Published var accountTestNotice: [String: (text: String, isError: Bool)] = [:]

    let backend: XPostBackend
    private let demo: Bool
    private let draftCache: DiskSnapshotCache<XThreadDraft>
    private let mediaDir: URL

    init(backend: XPostBackend, demo: Bool) {
        self.backend = backend
        self.demo = demo
        self.draftCache = DiskSnapshotCache(fileURL: ConfigStore.dir.appendingPathComponent("thread-draft.json"))
        self.mediaDir = ConfigStore.dir.appendingPathComponent("thread-media", isDirectory: true)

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

    func syncSelectedAccount(with spec: TabSpec) {
        let accounts = spec.xAccounts ?? []
        if !accounts.contains(where: { $0.id == selectedAccountID }) {
            selectedAccountID = activeAccount(in: spec)?.id ?? ""
        }
    }

    func updateText(at index: Int, _ newValue: String, limit: Int, autoSplit: Bool) {
        guard posts.indices.contains(index) else { return }
        confirmingSend = false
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
        confirmingSend = false
        let target = index.map { min(max($0 + 1, 0), posts.count) } ?? posts.count
        posts.insert(XThreadPostDraft(), at: target)
        persistDraft()
    }

    func removePost(at index: Int) {
        guard posts.indices.contains(index) else { return }
        confirmingSend = false
        if posts.count == 1 {
            posts[0] = XThreadPostDraft()
        } else {
            posts.remove(at: index)
        }
        persistDraft()
    }

    func movePost(at index: Int, by delta: Int) {
        let target = index + delta
        guard posts.indices.contains(index), posts.indices.contains(target) else { return }
        confirmingSend = false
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
        posts[postIndex].attachmentPaths.remove(at: attachmentIndex)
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
        confirmingSend = false
        lastPostedURLs = []
        statusNotice = nil
        posts = [XThreadPostDraft()]
        persistDraft()
    }

    func canSubmit(limit: Int) -> Bool {
        let active = nonEmptyPosts
        guard !active.isEmpty, !sending else { return false }
        return active.allSatisfy { post in
            let len = XWeightedTextCounter.analyze(post.text, maxLength: limit).weightedLength
            return len <= limit && (len > 0 || !post.attachmentPaths.isEmpty)
        }
    }

    func requestSendOrConfirm(
        spec: TabSpec,
        onVerifiedHandle: @escaping (_ accountID: String, _ handle: String) -> Void,
        onPostedToDiary: @escaping (_ firstPost: String, _ tweetURL: String) -> Void
    ) {
        let limit = (spec.xPremiumLongPosts ?? false) ? XWeightedTextCounter.maxPremiumLength : XWeightedTextCounter.maxStandardLength
        guard canSubmit(limit: limit) else {
            statusNotice = (L.s("有推文为空或超出字数上限", "One or more posts are empty or over the limit"), true)
            return
        }
        if !confirmingSend {
            confirmingSend = true
            return
        }
        confirmingSend = false
        let account = activeAccount(in: spec)
        let creds = credentials(for: account)
        guard creds.isComplete else {
            statusNotice = (L.s("请先在设置里配置 X API 密钥", "Configure X API keys in Settings first"), true)
            return
        }
        let payload = nonEmptyPosts
        sending = true
        statusNotice = nil
        lastPostedURLs = []

        Task {
            let result = await backend.postThread(posts: payload, credentials: creds, username: account?.handle)
            sending = false
            switch result {
            case .failure(let err):
                statusNotice = (err.message, true)
            case .success(let posted):
                lastPostedURLs = posted.map(\.url)
                if let account, let firstURL = posted.first?.url,
                   let handle = Self.extractHandle(from: firstURL), !handle.isEmpty {
                    onVerifiedHandle(account.id, handle)
                }
                if spec.xLogToDiary ?? true, let first = posted.first {
                    onPostedToDiary(payload.first?.text ?? first.text, first.url)
                }
                statusNotice = (
                    posted.count > 1
                        ? L.s("已发布 \(posted.count) 条串推", "Posted \(posted.count)-post thread")
                        : L.s("推文已发布", "Post published"),
                    false
                )
                if !demo {
                    posts = [XThreadPostDraft()]
                    persistDraft()
                }
            }
        }
    }

    func testAccount(_ account: XAccountProfile, credentials: XOAuth1Credentials, onVerified: @escaping (String) -> Void) {
        testingAccountID = account.id
        accountTestNotice[account.id] = nil
        Task {
            let result = await backend.verifyAccount(credentials: credentials)
            testingAccountID = nil
            switch result {
            case .success(let user):
                accountTestNotice[account.id] = (L.s("已连接 @\(user.username)", "Connected as @\(user.username)"), false)
                onVerified(user.username)
            case .failure(let err):
                accountTestNotice[account.id] = (err.message, true)
            }
        }
    }

    func persistDraft() {
        guard !demo else { return }
        draftCache.saveAsync(XThreadDraft(posts: posts, selectedAccountID: selectedAccountID.isEmpty ? nil : selectedAccountID))
    }

    private static func extractHandle(from urlString: String) -> String? {
        guard let url = URL(string: urlString) else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 3, parts[1] == "status", parts[0] != "i" else { return nil }
        return parts[0]
    }
}
