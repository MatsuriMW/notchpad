import CryptoKit
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct XPostFailure: Error {
    let message: String
    let partialPosted: [XPostedTweet]

    init(message: String, partialPosted: [XPostedTweet] = []) {
        self.message = message
        self.partialPosted = partialPosted
    }
}

@MainActor
protocol XPostBackend: AnyObject {
    func verifyAccount(credentials: XOAuth1Credentials) async -> Result<XVerifiedUser, BackendError>
    func postThread(posts: [XThreadPostDraft], credentials: XOAuth1Credentials, username: String?) async -> Result<[XPostedTweet], XPostFailure>
}

/// Direct X API v2 client using OAuth 1.0a (`CryptoKit` HMAC-SHA1) and `URLSession`.
@MainActor
final class XApiStore: XPostBackend {
    private static let baseURL = "https://api.x.com"
    private static let gifChunkBytes = 1024 * 1024
    private static let maxStatusPolls = 10

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 25
        cfg.timeoutIntervalForResource = 60
        return URLSession(configuration: cfg)
    }()

    func verifyAccount(credentials: XOAuth1Credentials) async -> Result<XVerifiedUser, BackendError> {
        guard credentials.isComplete else {
            return .failure(BackendError(message: L.s("凭证不完整，请填写全部 4 项密钥", "Incomplete credentials — fill in all 4 keys")))
        }
        switch await call(method: "GET", path: "/2/users/me", credentials: credentials) {
        case .failure(let err):
            return .failure(err)
        case .success(let json):
            guard let data = json["data"] as? [String: Any],
                  let id = data["id"] as? String,
                  let name = data["name"] as? String,
                  let username = data["username"] as? String
            else {
                return .failure(BackendError(message: L.s("/2/users/me 返回异常", "Unexpected reply from /2/users/me")))
            }
            return .success(XVerifiedUser(id: id, name: name, username: username))
        }
    }

    func postThread(
        posts: [XThreadPostDraft],
        credentials: XOAuth1Credentials,
        username: String?
    ) async -> Result<[XPostedTweet], XPostFailure> {
        guard credentials.isComplete else {
            return .failure(XPostFailure(message: L.s("请先在设置中配置 X API 密钥", "Configure X API keys in Settings first")))
        }
        let activePosts = posts.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !$0.attachmentPaths.isEmpty
        }
        guard !activePosts.isEmpty else {
            return .failure(XPostFailure(message: L.s("内容不能为空", "Post content cannot be empty")))
        }

        var posted: [XPostedTweet] = []
        var replyToID: String?
        var resolvedUsername = username

        if resolvedUsername == nil || resolvedUsername?.isEmpty == true {
            if case .success(let user) = await verifyAccount(credentials: credentials) {
                resolvedUsername = user.username
            }
        }

        for post in activePosts {
            var mediaIDs: [String] = []
            for path in post.attachmentPaths.prefix(XWeightedTextCounter.maxMediaPerPost) {
                switch await uploadMedia(filePath: path, credentials: credentials) {
                case .failure(let err):
                    if !posted.isEmpty {
                        return .failure(XPostFailure(
                            message: L.s(
                                "已发出 \(posted.count) 条，第 \(posted.count + 1) 条上传图片失败：\(err.message)",
                                "Posted \(posted.count), failed uploading media for #\(posted.count + 1): \(err.message)"
                            ),
                            partialPosted: posted
                        ))
                    }
                    return .failure(XPostFailure(message: err.message))
                case .success(let mediaID):
                    mediaIDs.append(mediaID)
                }
            }

            var payload: [String: Any] = ["text": post.text]
            if !mediaIDs.isEmpty {
                payload["media"] = ["media_ids": mediaIDs]
            }
            if let replyToID {
                payload["reply"] = ["in_reply_to_tweet_id": replyToID]
            }

            switch await call(method: "POST", path: "/2/tweets", body: payload, credentials: credentials) {
            case .failure(let err):
                if !posted.isEmpty {
                    return .failure(XPostFailure(
                        message: L.s(
                            "已发出 \(posted.count) 条，第 \(posted.count + 1) 条失败：\(err.message)",
                            "Posted \(posted.count), failed on #\(posted.count + 1): \(err.message)"
                        ),
                        partialPosted: posted
                    ))
                }
                return .failure(XPostFailure(message: err.message))
            case .success(let json):
                guard let data = json["data"] as? [String: Any],
                      let id = data["id"] as? String,
                      let text = data["text"] as? String
                else {
                    return .failure(XPostFailure(
                        message: L.s("/2/tweets 返回异常", "Unexpected reply from /2/tweets"),
                        partialPosted: posted
                    ))
                }
                let item = XPostedTweet(id: id, text: text, username: resolvedUsername)
                posted.append(item)
                replyToID = id
            }
        }
        return .success(posted)
    }

    private func uploadMedia(filePath: String, credentials: XOAuth1Credentials) async -> Result<String, BackendError> {
        let url = URL(fileURLWithPath: filePath)
        guard let data = try? Data(contentsOf: url) else {
            return .failure(BackendError(message: L.s("无法读取图片：\(url.lastPathComponent)", "Can't read image: \(url.lastPathComponent)")))
        }
        let mime = Self.mimeType(for: url.pathExtension)
        if mime == "image/gif" {
            return await uploadGif(data: data, credentials: credentials)
        }
        let body: [String: Any] = [
            "media": data.base64EncodedString(),
            "media_category": "tweet_image",
            "media_type": mime,
        ]
        return await call(method: "POST", path: "/2/media/upload", body: body, credentials: credentials)
            .flatMap(Self.extractMediaID)
    }

    private func uploadGif(data: Data, credentials: XOAuth1Credentials) async -> Result<String, BackendError> {
        let initBody: [String: Any] = [
            "media_type": "image/gif",
            "total_bytes": data.count,
            "media_category": "tweet_gif",
        ]
        let mediaID: String
        switch await call(method: "POST", path: "/2/media/upload/initialize", body: initBody, credentials: credentials)
            .flatMap(Self.extractMediaID) {
        case .failure(let err): return .failure(err)
        case .success(let id): mediaID = id
        }

        var offset = 0
        var segmentIndex = 0
        while offset < data.count {
            let end = min(offset + Self.gifChunkBytes, data.count)
            let chunk = data.subdata(in: offset..<end)
            let appendBody: [String: Any] = [
                "media": chunk.base64EncodedString(),
                "segment_index": segmentIndex,
            ]
            if case .failure(let err) = await call(
                method: "POST",
                path: "/2/media/upload/\(mediaID)/append",
                body: appendBody,
                credentials: credentials
            ) {
                return .failure(err)
            }
            offset = end
            segmentIndex += 1
        }

        let finalized: [String: Any]
        switch await call(method: "POST", path: "/2/media/upload/\(mediaID)/finalize", credentials: credentials) {
        case .failure(let err): return .failure(err)
        case .success(let json): finalized = json
        }
        return await awaitProcessing(mediaID: mediaID, initialJSON: finalized, credentials: credentials)
    }

    private func awaitProcessing(
        mediaID: String,
        initialJSON: [String: Any],
        credentials: XOAuth1Credentials
    ) async -> Result<String, BackendError> {
        var json = initialJSON
        for _ in 0..<Self.maxStatusPolls {
            let info = (json["data"] as? [String: Any])?["processing_info"] as? [String: Any]
            guard let state = info?["state"] as? String else { return .success(mediaID) }
            if state == "succeeded" { return .success(mediaID) }
            if state == "failed" {
                return .failure(BackendError(message: L.s("X 无法处理该动图", "X couldn't process the uploaded GIF")))
            }
            let waitSecs = max(1, (info?["check_after_secs"] as? Double) ?? 1)
            try? await Task.sleep(for: .milliseconds(Int(waitSecs * 1000)))
            switch await call(
                method: "GET",
                path: "/2/media/upload",
                query: ["command": "STATUS", "media_id": mediaID],
                credentials: credentials
            ) {
            case .failure(let err): return .failure(err)
            case .success(let next): json = next
            }
        }
        return .failure(BackendError(message: L.s("等待 X 处理动图超时", "Timed out waiting for X to process GIF")))
    }

    private func call(
        method: String,
        path: String,
        query: [String: String] = [:],
        body: [String: Any]? = nil,
        credentials: XOAuth1Credentials
    ) async -> Result<[String: Any], BackendError> {
        let baseStringURL = "\(Self.baseURL)\(path)"
        let encodedQuery = query
            .sorted { $0.key < $1.key }
            .map { "\(XOAuth1SignatureBase.percentEncode($0.key))=\(XOAuth1SignatureBase.percentEncode($0.value))" }
            .joined(separator: "&")
        guard let requestURL = URL(string: encodedQuery.isEmpty ? baseStringURL : "\(baseStringURL)?\(encodedQuery)") else {
            return .failure(BackendError(message: L.s("无效请求地址", "Invalid request URL")))
        }

        var request = URLRequest(url: requestURL)
        request.httpMethod = method
        let authHeader = XOAuth1SignatureBase.buildAuthorizationHeader(
            method: method,
            url: baseStringURL,
            credentials: credentials,
            params: query,
            hmacSHA1: { key, message in
                let symmetric = SymmetricKey(data: key)
                let mac = HMAC<Insecure.SHA1>.authenticationCode(for: message, using: symmetric)
                return Data(mac)
            }
        )
        request.setValue(authHeader, forHTTPHeaderField: "Authorization")

        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }

        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status >= 400 {
                return .failure(BackendError(message: XOAuth1SignatureBase.extractApiError(status: status, bodyData: data)))
            }
            if data.isEmpty { return .success([:]) }
            let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            return .success(parsed)
        } catch {
            return .failure(BackendError(message: error.localizedDescription))
        }
    }

    private static func extractMediaID(_ json: [String: Any]) -> Result<String, BackendError> {
        if let data = json["data"] as? [String: Any], let id = data["id"] as? String {
            return .success(id)
        }
        return .failure(BackendError(message: L.s("上传媒体未返回 ID", "X media upload returned no media id")))
    }

    private static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "gif": return "image/gif"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "bmp": return "image/bmp"
        case "tif", "tiff": return "image/tiff"
        default: return "image/png"
        }
    }
}
