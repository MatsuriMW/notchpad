import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Unified inline renderer for `[[WikiLink]]`, web links/URIs, file paths, filenames, and inline code.
/// Keeps edit/copy/open targets intact while applying x-height-aligned monospace and smart compaction.
struct RichEntityText: View {
    let text: String
    var fontSize: CGFloat = 13
    var weight: Font.Weight = .regular
    var color: Color = Theme.text
    var strikethrough = false
    var strikethroughColor: Color = Theme.faint
    var lineLimit: Int? = 2
    var maxURLLength: Int = 38
    var maxPathDirLength: Int = 24

    private var monoSize: CGFloat {
        max(10, floor(fontSize - 1))
    }

    var body: some View {
        Text(attributedContent)
            .lineLimit(lineLimit)
            .truncationMode(.tail)
    }

    private static let attributedCache = RichEntityAttributedCache()

    private var attributedContent: AttributedString {
        let key = RichEntityCacheKey(
            text: RichEntityUTF8Key(string: text),
            fontSize: Int(fontSize * 2),
            weight: weight,
            color: color,
            strikethrough: strikethrough,
            strikeColor: strikethrough ? strikethroughColor : nil,
            maxURLLength: maxURLLength,
            maxPathDirLength: maxPathDirLength
        )
        let shouldCache = text.utf8.count <= 512
        if shouldCache, let cached = Self.attributedCache.get(key) {
            return cached
        }
        let segments = InlineEntityParser.parse(text)
        guard !segments.isEmpty else {
            return AttributedString("")
        }
        let bodyFont = Font.system(size: fontSize, weight: weight)
        let monoFont = Font.system(size: monoSize, weight: .regular, design: .monospaced)
        let monoMediumFont = Font.system(size: monoSize, weight: .medium, design: .monospaced)
        let pathTint = Color.white.opacity(strikethrough ? 0.045 : 0.085)
        let codeTint = Color.white.opacity(strikethrough ? 0.04 : 0.07)

        var out = AttributedString()
        for segment in segments {
            switch segment {
            case .plain(let chunk):
                var part = AttributedString(chunk)
                part.font = bodyFont
                part.foregroundColor = color
                applyStrike(&part)
                out.append(part)

            case .wikiLink(let link):
                var part = AttributedString("\u{200A}\(link.displayText)\u{200A}")
                part.font = Font.system(size: fontSize, weight: .medium)
                part.foregroundColor = strikethrough ? Theme.violet.opacity(0.65) : Theme.violet
                part.backgroundColor = Theme.violet.opacity(strikethrough ? 0.06 : 0.12)
                part.underlineStyle = Text.LineStyle(pattern: .solid, color: Theme.violet.opacity(strikethrough ? 0.20 : 0.32))
                applyStrike(&part)
                out.append(part)

            case .webLink(let web):
                let compact = InlineEntityFormatter.formatWebLink(web, maxLength: maxURLLength).displayText
                var part = AttributedString(compact)
                part.font = Font.system(size: fontSize, weight: .medium)
                part.foregroundColor = strikethrough ? Theme.cyan.opacity(0.62) : Theme.cyan
                part.underlineStyle = Text.LineStyle(pattern: .solid, color: Theme.cyan.opacity(strikethrough ? 0.22 : 0.38))
                applyStrike(&part)
                out.append(part)

            case .filePath(let fp):
                if let alias = fp.alias, !alias.isEmpty {
                    var part = AttributedString(alias)
                    part.font = Font.system(size: fontSize, weight: .medium)
                    part.foregroundColor = strikethrough ? Theme.cyan.opacity(0.62) : Theme.cyan
                    part.underlineStyle = Text.LineStyle(pattern: .solid, color: Theme.cyan.opacity(strikethrough ? 0.22 : 0.38))
                    applyStrike(&part)
                    out.append(part)
                } else {
                    let parts = InlineEntityFormatter.formatFilePath(fp, maxDirectoryLength: maxPathDirLength)
                    appendTokenPad(to: &out, background: pathTint)
                    if !parts.directoryPrefix.isEmpty {
                        var dirPart = AttributedString(parts.directoryPrefix)
                        dirPart.font = monoFont
                        dirPart.foregroundColor = strikethrough ? Theme.faint : Theme.dim
                        dirPart.backgroundColor = pathTint
                        applyStrike(&dirPart)
                        out.append(dirPart)
                    }
                    var filePart = AttributedString(parts.fileName)
                    filePart.font = monoMediumFont
                    filePart.foregroundColor = strikethrough ? Theme.dim : Theme.text.opacity(0.95)
                    filePart.backgroundColor = pathTint
                    applyStrike(&filePart)
                    out.append(filePart)
                    if let lineSuffix = parts.lineSuffix {
                        var linePart = AttributedString(lineSuffix)
                        linePart.font = monoFont
                        linePart.foregroundColor = strikethrough ? Theme.faint : Theme.dim
                        linePart.backgroundColor = pathTint
                        applyStrike(&linePart)
                        out.append(linePart)
                    }
                    appendTokenPad(to: &out, background: pathTint)
                }

            case .fileName(let fn):
                appendTokenPad(to: &out, background: pathTint)
                var namePart = AttributedString(fn.name)
                namePart.font = monoMediumFont
                namePart.foregroundColor = strikethrough ? Theme.dim : Theme.text.opacity(0.95)
                namePart.backgroundColor = pathTint
                applyStrike(&namePart)
                out.append(namePart)
                if let lineSuffix = fn.lineSuffix {
                    var linePart = AttributedString(lineSuffix)
                    linePart.font = monoFont
                    linePart.foregroundColor = strikethrough ? Theme.faint : Theme.dim
                    linePart.backgroundColor = pathTint
                    applyStrike(&linePart)
                    out.append(linePart)
                }
                appendTokenPad(to: &out, background: pathTint)

            case .inlineCode(let code):
                var part = AttributedString("\u{200A}\(code)\u{200A}")
                part.font = monoFont
                part.foregroundColor = strikethrough ? Theme.dim : Theme.text.opacity(0.84)
                part.backgroundColor = codeTint
                applyStrike(&part)
                out.append(part)
            }
        }
        if shouldCache {
            Self.attributedCache.set(key, value: out)
        }
        return out
    }

    private func appendTokenPad(to out: inout AttributedString, background: Color) {
        var pad = AttributedString("\u{200A}")
        pad.font = Font.system(size: monoSize, design: .monospaced)
        pad.backgroundColor = background
        applyStrike(&pad)
        out.append(pad)
    }

    private func applyStrike(_ part: inout AttributedString) {
        if strikethrough {
            part.strikethroughStyle = Text.LineStyle(pattern: .solid, color: strikethroughColor)
        }
    }
}

/// Standalone path/filename display without background fill (avoids chip-in-card nesting).
struct PathDisplayLabel: View {
    let rawPath: String
    var lineSuffix: String? = nil
    var fontSize: CGFloat = 10
    var directoryColor: Color = Theme.faint
    var fileColor: Color = Theme.text.opacity(0.86)
    var lineLimit: Int = 1
    var maxDirectoryLength: Int = 28

    var body: some View {
        Text(attributedPath)
            .lineLimit(lineLimit)
            .truncationMode(.middle)
    }

    private var attributedPath: AttributedString {
        let parts = InlineEntityFormatter.formatRawPath(rawPath, lineSuffix: lineSuffix, maxDirectoryLength: maxDirectoryLength)
        var out = AttributedString()
        if !parts.directoryPrefix.isEmpty {
            var dirPart = AttributedString(parts.directoryPrefix)
            dirPart.font = Font.system(size: fontSize, weight: .regular, design: .monospaced)
            dirPart.foregroundColor = directoryColor
            out.append(dirPart)
        }
        var leafPart = AttributedString(parts.fileName)
        leafPart.font = Font.system(size: fontSize, weight: .medium, design: .monospaced)
        leafPart.foregroundColor = fileColor
        out.append(leafPart)
        if let lineSuffix = parts.lineSuffix {
            var linePart = AttributedString(lineSuffix)
            linePart.font = Font.system(size: fontSize, weight: .regular, design: .monospaced)
            linePart.foregroundColor = directoryColor
            out.append(linePart)
        }
        return out
    }
}

private struct RichEntityUTF8Key: Hashable {
    let string: String

    init(string: String) {
        var s = string
        s.makeContiguousUTF8()
        self.string = s
    }

    func hash(into hasher: inout Hasher) {
        var s = string
        s.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
    }

    static func == (lhs: RichEntityUTF8Key, rhs: RichEntityUTF8Key) -> Bool {
        var a = lhs.string
        var b = rhs.string
        return a.withUTF8 { bufA in
            b.withUTF8 { bufB in
                guard bufA.count == bufB.count else { return false }
                guard bufA.count > 0, let pA = bufA.baseAddress, let pB = bufB.baseAddress else { return true }
                return pA == pB || memcmp(pA, pB, bufA.count) == 0
            }
        }
    }
}

private struct RichEntityCacheKey: Hashable {
    let text: RichEntityUTF8Key
    let fontSize: Int
    let weight: Font.Weight
    let color: Color
    let strikethrough: Bool
    let strikeColor: Color?
    let maxURLLength: Int
    let maxPathDirLength: Int
}

private final class RichEntityAttributedCache: @unchecked Sendable {
    private var lock = os_unfair_lock()
    private let maxEntries = 512
    private var storage: [RichEntityCacheKey: AttributedString] = [:]

    init() {
        storage.reserveCapacity(maxEntries)
    }

    func get(_ key: RichEntityCacheKey) -> AttributedString? {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        return storage[key]
    }

    func set(_ key: RichEntityCacheKey, value: AttributedString) {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        if storage.count >= maxEntries {
            storage.removeAll(keepingCapacity: true)
        }
        storage[key] = value
    }
}
