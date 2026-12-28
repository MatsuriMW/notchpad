import Foundation

public struct CachedSnapshot<T: Codable & Sendable>: Codable, Sendable {
    public let savedAt: Date
    public let value: T

    public init(savedAt: Date, value: T) {
        self.savedAt = savedAt
        self.value = value
    }
}

public struct DiskSnapshotCache<T: Codable & Sendable>: Sendable {
    private static var writeQueue: DispatchQueue {
        DiskSnapshotCacheQueue.shared
    }

    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func defaultURL(name: String) -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/NotchPad", isDirectory: true)
            .appendingPathComponent("\(name).json")
    }

    public func load() -> CachedSnapshot<T>? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(CachedSnapshot<T>.self, from: data)
    }

    public func save(_ value: T, at date: Date = Date()) {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(CachedSnapshot(savedAt: date, value: value)) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    /// Writes the snapshot off the caller's thread on a shared serial utility queue.
    public func saveAsync(_ value: T, at date: Date = Date()) {
        let url = fileURL
        Self.writeQueue.async {
            let fm = FileManager.default
            let dir = url.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(CachedSnapshot(savedAt: date, value: value)) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

private enum DiskSnapshotCacheQueue {
    static let shared = DispatchQueue(label: "io.github.jianing1117.notchpad.disk-cache", qos: .utility)
}
