import Foundation

/// Read-only item parsed from a Markdown heading section (used by the pinned card).
public struct PinnedItem: Identifiable, Equatable, Sendable {
    public let id: Int
    public let tag: String?
    public let text: String
    public let done: Bool

    public init(id: Int, tag: String?, text: String, done: Bool) {
        self.id = id
        self.tag = tag
        self.text = text
        self.done = done
    }
}

public struct PinnedList: Equatable, Sendable {
    /// Year-month extracted from the heading, e.g. `"2026-10"`.
    public var month: String?
    public var items: [PinnedItem]

    public init(month: String?, items: [PinnedItem]) {
        self.month = month
        self.items = items
    }

    /// Returns true when the heading's year-month differs from `referenceDate`'s month.
    public func isStale(referenceDate: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let month else { return false }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.calendar = calendar
        df.timeZone = calendar.timeZone
        df.dateFormat = "yyyy-MM"
        return month != df.string(from: referenceDate)
    }
}

public enum PinnedMarkdownParser {
    public static func parse(_ text: String, heading: String) -> PinnedList {
        let split = MarkdownLinePrimitives.splitLines(text)
        let fmEnd = MarkdownLinePrimitives.frontmatterEndIndex(in: split.lines)
        let codeLines = MarkdownLinePrimitives.fencedCodeLineMask(in: split.lines)

        var inSection = false
        var result = PinnedList(month: nil, items: [])

        for idx in (fmEnd + 1)..<split.lines.count {
            if codeLines[idx] { continue }
            let raw = split.lines[idx]
            let line = raw.trimmingCharacters(in: .whitespaces)

            if let matchedHeading = MarkdownLinePrimitives.matchHeading(line) {
                if inSection { break }
                if matchedHeading.text.contains(heading) {
                    inSection = true
                    if let r = matchedHeading.text.range(of: #"\d{4}-\d{1,2}"#, options: .regularExpression) {
                        result.month = String(matchedHeading.text[r])
                    }
                }
                continue
            }

            guard inSection, let bullet = MarkdownLinePrimitives.matchBullet(line) else { continue }
            var body = bullet.body
            var done = false
            if let box = MarkdownLinePrimitives.matchCheckbox(body) {
                done = box.done
                body = box.remainder
            }
            body = body.trimmingCharacters(in: .whitespaces)

            var tag: String?
            for (open, close) in [("【", "】"), ("[", "]")] where body.hasPrefix(open) {
                if let end = body.firstIndex(of: Character(close)), end > body.index(after: body.startIndex) {
                    tag = String(body[body.index(after: body.startIndex)..<end])
                    body = String(body[body.index(after: end)...]).trimmingCharacters(in: .whitespaces)
                }
                break
            }
            if !body.isEmpty {
                result.items.append(PinnedItem(id: result.items.count, tag: tag, text: body, done: done))
            }
        }
        return result
    }
}
