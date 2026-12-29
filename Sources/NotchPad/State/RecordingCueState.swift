import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct RecordingCueItem: Equatable, Sendable {
    let id: String
    let stableKey: String?
    let title: String
    var bullets: [String]
    let sourceFilePath: String?
    var lineIndex: Int?
    var expectedRawLine: String?

    init(
        id: String,
        stableKey: String? = nil,
        title: String,
        bullets: [String],
        sourceFilePath: String? = nil,
        lineIndex: Int? = nil,
        expectedRawLine: String? = nil
    ) {
        self.id = id
        self.stableKey = stableKey
        self.title = title
        self.bullets = bullets.isEmpty ? [title] : bullets
        self.sourceFilePath = sourceFilePath
        self.lineIndex = lineIndex
        self.expectedRawLine = expectedRawLine
    }

    static func from(_ item: MarkdownPipelineItem, stripTags: Bool = false) -> RecordingCueItem {
        let extracted = item.childLines.compactMap { line -> String? in
            let stripped = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !stripped.isEmpty else { return nil }
            var body = MarkdownLinePrimitives.matchBullet(stripped)?.body ?? stripped
            if let box = MarkdownLinePrimitives.matchCheckbox(body) {
                body = box.remainder
            }
            let cleaned = MarkdownLinePrimitives.cleanDisplayTitle(body)
            return cleaned.isEmpty ? nil : cleaned
        }
        let cleanTitle = stripTags ? item.plainTitleWithoutTags : item.title
        return RecordingCueItem(
            id: item.id,
            stableKey: item.stableKey,
            title: cleanTitle,
            bullets: extracted.isEmpty ? [cleanTitle] : extracted,
            sourceFilePath: item.filePath,
            lineIndex: item.lineIndex,
            expectedRawLine: item.rawLine
        )
    }
}

/// Manages the notch Focus / Cue Strip and Presentation / Recording Shield state.
@MainActor
final class RecordingCueState: ObservableObject {
    @Published private(set) var activeCue: RecordingCueItem?
    @Published private(set) var stepIndex: Int = 0
    @Published private(set) var shieldEnabled: Bool = false

    var activeSpec: TabSpec?
    var onCueStateChanged: ((Bool) -> Void)?
    var onShieldChanged: ((Bool) -> Void)?

    func start(_ item: RecordingCueItem, spec: TabSpec? = nil) {
        activeCue = item
        activeSpec = spec
        stepIndex = 0
        onCueStateChanged?(true)
    }

    func stop() {
        guard activeCue != nil else { return }
        activeCue = nil
        activeSpec = nil
        stepIndex = 0
        onCueStateChanged?(false)
    }

    func stepNext() {
        guard let cue = activeCue, !cue.bullets.isEmpty else { return }
        stepIndex = min(stepIndex + 1, cue.bullets.count - 1)
    }

    func stepPrevious() {
        guard activeCue != nil else { return }
        stepIndex = max(stepIndex - 1, 0)
    }

    func jump(to index: Int) {
        guard let cue = activeCue, !cue.bullets.isEmpty else { return }
        stepIndex = min(max(index, 0), cue.bullets.count - 1)
    }

    func setShield(_ enabled: Bool) {
        guard shieldEnabled != enabled else { return }
        shieldEnabled = enabled
        onShieldChanged?(enabled)
    }

    func toggleShield() {
        setShield(!shieldEnabled)
    }

    func updateAfterAppend(items: [MarkdownPipelineItem]) {
        guard let current = activeCue else { return }
        let updated: MarkdownPipelineItem? = {
            if let path = current.sourceFilePath, let key = current.stableKey,
               let byKey = items.first(where: { $0.filePath == path && $0.stableKey == key }) {
                return byKey
            }
            return items.first(where: { $0.id == current.id })
        }()
        guard let updated else { return }
        let refreshed = RecordingCueItem.from(updated, stripTags: activeSpec?.resolvedPipelineMode == .tags)
        activeCue = refreshed
        stepIndex = min(max(stepIndex, 0), max(0, refreshed.bullets.count - 1))
    }
}
