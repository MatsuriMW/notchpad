import Foundation

public struct XThreadPostDraft: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var text: String
    public var attachmentPaths: [String]

    public init(id: UUID = UUID(), text: String = "", attachmentPaths: [String] = []) {
        self.id = id
        self.text = text
        self.attachmentPaths = attachmentPaths
    }
}

public struct XThreadDraft: Codable, Equatable, Sendable {
    public var posts: [XThreadPostDraft]
    public var selectedAccountID: String?
    public var updatedAt: Date

    public init(posts: [XThreadPostDraft], selectedAccountID: String? = nil, updatedAt: Date = Date()) {
        self.posts = posts
        self.selectedAccountID = selectedAccountID
        self.updatedAt = updatedAt
    }
}

public struct XAccountProfile: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var handle: String?

    public init(id: String, name: String, handle: String? = nil) {
        self.id = id
        self.name = name
        self.handle = handle
    }

    public static func makeSafeID() -> String {
        let raw = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        return String(raw.prefix(16))
    }
}

public struct XVerifiedUser: Equatable, Sendable {
    public let id: String
    public let name: String
    public let username: String

    public init(id: String, name: String, username: String) {
        self.id = id
        self.name = name
        self.username = username
    }
}

public struct XPostedTweet: Equatable, Sendable {
    public let id: String
    public let text: String
    public let url: String

    public init(id: String, text: String, username: String? = nil) {
        self.id = id
        self.text = text
        if let username, !username.isEmpty {
            self.url = "https://x.com/\(username)/status/\(id)"
        } else {
            self.url = "https://x.com/i/web/status/\(id)"
        }
    }
}

/// Serialization helpers between NotchPad thread drafts and Thread Studio's Obsidian `THREAD START/END` format.
public enum XThreadDocument {
    public static let startMarker = "THREAD START"
    public static let endMarker = "THREAD END"

    public static func formatAsObsidianThread(_ posts: [XThreadPostDraft]) -> String {
        let nonEmpty = posts
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !nonEmpty.isEmpty else { return "" }
        let body = nonEmpty.joined(separator: "\n\n---\n\n")
        return "\(startMarker)\n\n\(body)\n\n\(endMarker)"
    }

    public static func parseObsidianThread(_ text: String) -> [String]? {
        let lines = text.components(separatedBy: .newlines)
        var inFence = false
        var startIdx: Int?
        var endIdx: Int?

        for (i, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
                continue
            }
            if inFence { continue }
            if startIdx == nil && trimmed == startMarker {
                startIdx = i
            } else if startIdx != nil && trimmed == endMarker {
                endIdx = i
                break
            }
        }

        guard let s = startIdx, let e = endIdx, e > s else { return nil }
        var segments: [[String]] = [[]]
        var fenceInside = false
        for i in (s + 1)..<e {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fenceInside.toggle()
                segments[segments.count - 1].append(line)
            } else if !fenceInside && trimmed == "---" {
                segments.append([])
            } else {
                segments[segments.count - 1].append(line)
            }
        }

        let cleaned = segments.compactMap { seg -> String? in
            var lo = 0
            var hi = seg.count
            while lo < hi && seg[lo].trimmingCharacters(in: .whitespaces).isEmpty { lo += 1 }
            while hi > lo && seg[hi - 1].trimmingCharacters(in: .whitespaces).isEmpty { hi -= 1 }
            guard lo < hi else { return nil }
            return seg[lo..<hi].joined(separator: "\n")
        }
        return cleaned.isEmpty ? nil : cleaned
    }

    public static func formatDiaryDoneEntry(firstPostText: String, tweetURL: String, tag: String?) -> String {
        let firstLine = firstPostText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty }) ?? "X thread"
        let snippet = firstLine.count > 48 ? String(firstLine.prefix(47)) + "…" : firstLine
        let cleanTag: String
        if let raw = tag?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            cleanTag = raw.hasPrefix("#") ? " \(raw)" : " #\(raw)"
        } else {
            cleanTag = ""
        }
        return "发布 X 推文：\(snippet) [链接](\(tweetURL))\(cleanTag)"
    }
}
