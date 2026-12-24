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
    static func load(_ path: String, heading: String) -> Result<PinnedList, BackendError> {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            let name = (path as NSString).lastPathComponent
            return .failure(BackendError(message: L.s("读不到 \(name)", "Can't read \(name)")))
        }
        return .success(parse(text, heading: heading))
    }

    static func parse(_ text: String, heading: String) -> PinnedList {
        PinnedMarkdownParser.parse(text, heading: heading)
    }
}
