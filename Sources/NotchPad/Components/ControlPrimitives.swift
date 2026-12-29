import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Entry specification for `DropdownMenuTrigger`'s native AppKit `NSMenu`.
enum DropdownMenuEntry {
    case action(
        title: String,
        selected: Bool = false,
        destructive: Bool = false,
        enabled: Bool = true,
        perform: () -> Void
    )
    case separator
}

/// Full-bounds clickable dropdown trigger backed by a native `NSMenu`.
/// Eliminates SwiftUI's tiny hit-target bug when overlaying transparent `Menu` labels over custom pills.
struct DropdownMenuTrigger<Label: View>: View {
    let entries: () -> [DropdownMenuEntry]
    var helpText: String = ""
    var clipCapsule: Bool = true
    @ViewBuilder var label: (_ isHovered: Bool) -> Label

    @State private var isHovered = false
    @StateObject private var anchor = DropdownAnchorBox()

    var body: some View {
        let button = Button(action: presentMenu) {
            label(isHovered)
        }
        .buttonStyle(.plain)
        .background(DropdownAnchorView(box: anchor))

        Group {
            if clipCapsule {
                button.contentShape(Capsule())
            } else {
                button.contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .onHover { isHovered = $0 }
        .help(helpText)
    }

    private func presentMenu() {
        guard let view = anchor.view, view.window != nil else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        var retainedTargets: [DropdownMenuActionBox] = []

        for entry in entries() {
            switch entry {
            case .separator:
                menu.addItem(.separator())
            case .action(let title, let selected, let destructive, let enabled, let perform):
                let target = DropdownMenuActionBox(perform: perform)
                retainedTargets.append(target)
                let item = NSMenuItem(
                    title: title,
                    action: #selector(DropdownMenuActionBox.invoke),
                    keyEquivalent: ""
                )
                item.target = target
                item.state = selected ? .on : .off
                item.isEnabled = enabled
                if destructive {
                    item.attributedTitle = NSAttributedString(
                        string: title,
                        attributes: [
                            .font: NSFont.menuFont(ofSize: 0),
                            .foregroundColor: NSColor.systemPink,
                        ]
                    )
                }
                menu.addItem(item)
            }
        }

        withExtendedLifetime(retainedTargets) {
            menu.popUp(
                positioning: nil,
                at: NSPoint(x: 0, y: view.bounds.height + 4),
                in: view
            )
        }
    }
}

@MainActor
private final class DropdownAnchorBox: ObservableObject {
    weak var view: NSView?
}

@MainActor
private final class DropdownMenuActionBox: NSObject {
    private let perform: () -> Void

    init(perform: @escaping () -> Void) {
        self.perform = perform
    }

    @objc func invoke() {
        perform()
    }
}

private final class DropdownAnchorNSView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct DropdownAnchorView: NSViewRepresentable {
    let box: DropdownAnchorBox

    func makeNSView(context: Context) -> DropdownAnchorNSView {
        let view = DropdownAnchorNSView()
        box.view = view
        return view
    }

    func updateNSView(_ nsView: DropdownAnchorNSView, context: Context) {
        box.view = nsView
    }
}

/// Shared selectable pill button used across filters, scope switchers, day chips, and settings options.
struct SelectablePill: View {
    let title: String
    let selected: Bool
    var accent: Color = Theme.text.opacity(0.9)
    var selectedForeground: Color = Color.black
    var unselectedFill: Color = Theme.field
    var leadingDotColor: Color? = nil
    var count: Int? = nil
    var countHighlightColor: Color? = nil
    var fontSize: CGFloat = 10.5
    var horizontalPadding: CGFloat = 8
    var verticalPadding: CGFloat = 2.5
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let leadingDotColor {
                    Circle()
                        .fill(leadingDotColor)
                        .frame(width: 5.5, height: 5.5)
                }
                Text(title)
                    .lineLimit(1)
                if let count {
                    Text("\(count)")
                        .monospacedDigit()
                        .foregroundStyle(
                            selected
                                ? selectedForeground.opacity(0.75)
                                : (countHighlightColor ?? Theme.dim.opacity(0.75))
                        )
                }
            }
            .font(.system(size: fontSize, weight: selected ? .semibold : .regular))
            .monospacedDigit()
            .foregroundStyle(selected ? selectedForeground : (isHovered ? Theme.text.opacity(0.88) : Theme.dim))
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(
                Capsule().fill(selected ? accent : (isHovered ? Theme.field.opacity(1.5) : unselectedFill))
            )
            .fixedSize()
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Compact toolbar icon button with consistent hit target and subtle hover state.
struct ToolbarIconButton: View {
    let systemName: String
    var color: Color = Theme.dim
    var size: CGFloat = 10
    var frameSize: CGFloat = 18
    let helpText: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(isHovered ? Theme.text.opacity(0.9) : color)
                .frame(width: frameSize, height: frameSize)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isHovered ? Theme.hover : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

/// Shared list count / search match summary caption.
struct ListSummaryLabel: View {
    let text: String
    var color: Color = Theme.dim

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
    }
}
