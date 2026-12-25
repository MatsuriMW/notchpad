import AppKit
import SwiftUI

struct SourceGate<Content: View>: View {
    enum Pane {
        case reminders, calendars, automation
        var url: URL {
            switch self {
            case .reminders:
                return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")!
            case .calendars:
                return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!
            case .automation:
                return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
            }
        }
    }

    let state: SourceState
    let what: String
    let pane: Pane
    @ViewBuilder let content: () -> Content

    var body: some View {
        switch state {
        case .denied:
            VStack(alignment: .leading, spacing: 8) {
                Text(L.s("还没有权限读写「\(what)」。", "NotchPad doesn't have access to \(what) yet."))
                    .foregroundStyle(Theme.text)
                Text(L.s("到 系统设置 › 隐私与安全性 里，把「刘海记」的开关打开，再回来就好。",
                         "Turn NotchPad on in System Settings › Privacy & Security, then come back."))
                    .foregroundStyle(Theme.dim)
                Button(L.s("打开系统设置", "Open System Settings")) { NSWorkspace.shared.open(pane.url) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.cyan)
            }
            .font(.system(size: 12.5))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        case .failed(let message):
            Text(L.s("读取「\(what)」出错：\(message)", "Couldn't read \(what): \(message)"))
                .font(.system(size: 12))
                .foregroundStyle(Theme.dim)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        default:
            content()
        }
    }
}

struct Hint: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Theme.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.top, 10)
    }
}

struct EmptyLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(Theme.faint)
            .padding(.leading, 34)
            .padding(.vertical, 3)
    }
}

struct SectionHeader: View {
    let title: String
    var count: String?
    let color: Color
    var first = false
    var collapsed: Bool? = nil
    var onToggleCollapse: (() -> Void)? = nil
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            if let collapsed, let onToggleCollapse {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { onToggleCollapse() }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Theme.faint)
                        .rotationEffect(.degrees(collapsed ? 0 : 90))
                        .animation(.easeOut(duration: 0.14), value: collapsed)
                        .frame(width: 12, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(collapsed ? L.s("展开分组", "Expand section") : L.s("折叠分组", "Collapse section"))
            }

            let titleContent = HStack(spacing: 7) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(color)
                if let count {
                    Text(count)
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.faint)
                }
                Spacer()
            }
            .contentShape(Rectangle())

            if let action {
                Button(action: action) { titleContent }
                    .buttonStyle(.plain)
                    .help(L.s("点一下，上面的输入框就加到这一段", "Click to make the input add to this section"))
            } else if let onToggleCollapse {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { onToggleCollapse() }
                } label: { titleContent }
                    .buttonStyle(.plain)
            } else {
                titleContent
            }
        }
        .padding(.leading, 10)
        .padding(.top, first ? 4 : 12)
        .padding(.bottom, 3)
    }
}
