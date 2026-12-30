import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

extension ThreadComposerState {
    func canSubmit(limit: Int) -> Bool {
        let active = nonEmptyPosts
        guard !active.isEmpty, !sending else { return false }
        return active.allSatisfy { post in
            let len = XWeightedTextCounter.analyze(post.text, maxLength: limit).weightedLength
            return len <= limit && (len > 0 || !post.attachmentPaths.isEmpty)
        }
    }

    func sendThread(
        spec: TabSpec,
        onVerifiedHandle: @escaping (_ accountID: String, _ handle: String) -> Void,
        onPostedToDiary: @escaping (_ firstPost: String, _ tweetURL: String) -> Void
    ) {
        let limit = (spec.xPremiumLongPosts ?? false) ? XWeightedTextCounter.maxPremiumLength : XWeightedTextCounter.maxStandardLength
        guard canSubmit(limit: limit) else {
            statusNotice = (L.s("有推文为空或超出字数上限", "One or more posts are empty or over the limit"), true)
            return
        }
        let account = activeAccount(in: spec)
        let creds = credentials(for: account)
        guard creds.isComplete else {
            if let account { setCredentialPresent(false, for: account.id) }
            statusNotice = (L.s("请先在设置里配置 X API 密钥", "Configure X API keys in Settings first"), true)
            return
        }
        let payload = nonEmptyPosts
        sending = true
        statusNotice = nil
        lastPostedURLs = []

        Task {
            await performSend(
                payload: payload,
                spec: spec,
                account: account,
                credentials: creds,
                onVerifiedHandle: onVerifiedHandle,
                onPostedToDiary: onPostedToDiary
            )
        }
    }

    func performSend(
        payload: [XThreadPostDraft],
        spec: TabSpec,
        account: XAccountProfile?,
        credentials: XOAuth1Credentials,
        onVerifiedHandle: @escaping (_ accountID: String, _ handle: String) -> Void,
        onPostedToDiary: @escaping (_ firstPost: String, _ tweetURL: String) -> Void
    ) async {
        let result = await backend.postThread(posts: payload, credentials: credentials, username: account?.handle)
        sending = false
        switch result {
        case .failure(let err):
            statusNotice = (err.message, true)
            if !err.partialPosted.isEmpty {
                recordPostedTweets(
                    err.partialPosted,
                    payload: payload,
                    spec: spec,
                    account: account,
                    onVerifiedHandle: onVerifiedHandle,
                    onPostedToDiary: onPostedToDiary
                )
                if !demo {
                    let sentSlice = payload.prefix(err.partialPosted.count)
                    let sentIDs = Set(sentSlice.map(\.id))
                    let sentMedia = sentSlice.flatMap(\.attachmentPaths)
                    posts.removeAll { sentIDs.contains($0.id) }
                    if posts.isEmpty {
                        posts = [XThreadPostDraft()]
                    }
                    cleanupManagedMedia(sentMedia)
                    persistDraft()
                }
            }
        case .success(let posted):
            recordPostedTweets(
                posted,
                payload: payload,
                spec: spec,
                account: account,
                onVerifiedHandle: onVerifiedHandle,
                onPostedToDiary: onPostedToDiary
            )
            statusNotice = (
                posted.count > 1
                    ? L.s("已发布 \(posted.count) 条串推", "Posted \(posted.count)-post thread")
                    : L.s("推文已发布", "Post published"),
                false
            )
            if !demo {
                let sentMedia = posts.flatMap(\.attachmentPaths)
                posts = [XThreadPostDraft()]
                cleanupManagedMedia(sentMedia)
                persistDraft()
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

    func cleanupManagedMedia(_ paths: [String]) {
        guard !demo, !paths.isEmpty else { return }
        let referenced = Set(posts.flatMap(\.attachmentPaths))
        let rootPrefix = mediaDir.standardizedFileURL.path + "/"
        let fm = FileManager.default
        for path in Set(paths) where !referenced.contains(path) {
            let resolved = URL(fileURLWithPath: path).standardizedFileURL.path
            guard resolved.hasPrefix(rootPrefix) else { continue }
            try? fm.removeItem(atPath: resolved)
        }
    }

    private func recordPostedTweets(
        _ posted: [XPostedTweet],
        payload: [XThreadPostDraft],
        spec: TabSpec,
        account: XAccountProfile?,
        onVerifiedHandle: @escaping (_ accountID: String, _ handle: String) -> Void,
        onPostedToDiary: @escaping (_ firstPost: String, _ tweetURL: String) -> Void
    ) {
        lastPostedURLs = posted.map(\.url)
        if let account, let firstURL = posted.first?.url,
           let handle = Self.extractHandle(from: firstURL), !handle.isEmpty {
            onVerifiedHandle(account.id, handle)
        }
        if spec.xLogToDiary ?? true, let first = posted.first {
            onPostedToDiary(payload.first?.text ?? first.text, first.url)
        }
    }

    private static func extractHandle(from urlString: String) -> String? {
        guard let url = URL(string: urlString) else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 3, parts[1] == "status", parts[0] != "i" else { return nil }
        return parts[0]
    }
}
