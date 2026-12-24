import SwiftUI

/// Renders shortcut symbols (`⌘`, `⌥`, `⇧`, `⌃`, `⏎`) using a proportional font with tracking
/// so wide modifier glyphs never collide or overlap as they do in `SF Mono`.
struct KeycapBadge: View {
    let text: String
    var color: Color = Theme.text
    var foreground: Color? = nil
    var background: Color? = nil
    var border: Color? = nil
    var pill = false
    var compact = false
    var tracking: CGFloat = 0.8

    var body: some View {
        let fg = foreground ?? color
        let bg = background ?? color.opacity(0.14)
        let label = Text(text)
            .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold))
            .tracking(tracking)
            .foregroundStyle(fg)
            .padding(.horizontal, compact ? 6 : 8)
            .padding(.vertical, compact ? 2 : 3)
            .fixedSize()

        if pill {
            label
                .background(
                    Capsule()
                        .fill(bg)
                        .overlay(Capsule().strokeBorder(border ?? .clear, lineWidth: border == nil ? 0 : 0.9))
                )
        } else {
            label
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(bg)
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(border ?? .clear, lineWidth: border == nil ? 0 : 0.9))
                )
        }
    }
}
