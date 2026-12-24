import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct WikiLinkText: View {
    let text: String
    var font: Font = .system(size: 13)
    var color: Color = Theme.text
    var strikethrough = false
    var strikethroughColor: Color = Theme.faint
    var lineLimit: Int? = 2

    var body: some View {
        Text(attributedContent)
            .lineLimit(lineLimit)
            .truncationMode(.tail)
    }

    private var attributedContent: AttributedString {
        let segments = WikiLinkParser.parse(text)
        guard !segments.isEmpty else {
            return AttributedString("")
        }
        var out = AttributedString()
        for segment in segments {
            switch segment {
            case .plain(let chunk):
                var part = AttributedString(chunk)
                part.font = font
                part.foregroundColor = color
                if strikethrough {
                    part.strikethroughStyle = Text.LineStyle(pattern: .solid, color: strikethroughColor)
                }
                out.append(part)
            case .wikiLink(let link):
                var part = AttributedString("\u{200A}\(link.displayText)\u{200A}")
                part.font = font.weight(.medium)
                part.foregroundColor = strikethrough ? Theme.violet.opacity(0.65) : Theme.violet
                part.backgroundColor = Theme.violet.opacity(strikethrough ? 0.06 : 0.12)
                part.underlineStyle = Text.LineStyle(pattern: .solid, color: Theme.violet.opacity(strikethrough ? 0.20 : 0.32))
                if strikethrough {
                    part.strikethroughStyle = Text.LineStyle(pattern: .solid, color: strikethroughColor)
                }
                out.append(part)
            }
        }
        return out
    }
}
