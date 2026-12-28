import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 置顶卡片：只读 Markdown 文件里某个「## 标题」下面的列表，不写回。
/// Pinned card: reads (never writes) the bullet list under one "## heading" of a Markdown file.
extension PinnedList {
    /// 「10月」/ "Oct"
    var monthLabel: String? {
        guard let month, let m = Int(month.split(separator: "-").last ?? "") else { return nil }
        return Fmt.month(m)
    }

    /// 标题里的月份不是这个月了，提醒一下该更新 / the heading's month has passed
    var isStale: Bool {
        isStale(referenceDate: Date())
    }
}

enum PinnedFile {
    private struct CacheKey: Hashable {
        let path: String
        let heading: String
    }

    private struct CacheEntry {
        let mtime: Date
        let list: PinnedList
    }

    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [CacheKey: CacheEntry] = [:]

        func get(_ key: CacheKey, mtime: Date) -> PinnedList? {
            lock.lock()
            defer { lock.unlock() }
            guard let entry = entries[key], entry.mtime == mtime else { return nil }
            return entry.list
        }

        func set(_ key: CacheKey, mtime: Date, list: PinnedList) {
            lock.lock()
            defer { lock.unlock() }
            entries[key] = CacheEntry(mtime: mtime, list: list)
        }

        func remove(path: String) {
            lock.lock()
            defer { lock.unlock() }
            entries = entries.filter { $0.key.path != path }
        }
    }

    private static let cache = Cache()

    static func load(_ path: String, heading: String) -> Result<PinnedList, BackendError> {
        let key = CacheKey(path: path, heading: heading)
        if let mtime = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date {
            if let cached = cache.get(key, mtime: mtime) {
                return .success(cached)
            }
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
                let name = (path as NSString).lastPathComponent
                return .failure(BackendError(message: L.s("读不到 \(name)", "Can't read \(name)")))
            }
            let list = parse(text, heading: heading)
            cache.set(key, mtime: mtime, list: list)
            return .success(list)
        }
        cache.remove(path: path)
        let name = (path as NSString).lastPathComponent
        return .failure(BackendError(message: L.s("读不到 \(name)", "Can't read \(name)")))
    }

    static func invalidate(_ path: String) {
        cache.remove(path: path)
    }

    static func parse(_ text: String, heading: String) -> PinnedList {
        PinnedMarkdownParser.parse(text, heading: heading)
    }
}
