import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct InputShell<Content: View>: View {
    var alignment: VerticalAlignment = .center
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(alignment: alignment, spacing: 10) { content() }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 34)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.field))
    }
}

func priorityColor(_ priority: TaskPriority) -> Color {
    switch priority {
    case .a: return Theme.pink
    case .b: return Theme.amber
    case .c: return Theme.cyan
    }
}
