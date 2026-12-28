import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct GitHubItemRow: View {
    let item: GitHubItem
    let accent: Color
    var showRepoPrefix = true
    var viewerLogin = ""
    let onOpen: () -> Void

    @State private var hover = false

    private var highlightAttention: Bool {
        item.isOpen && (
            item.isExternalHumanPR
            || item.hasFailingCI
            || item.hasMergeConflict
            || (item.kind == .pr && !item.isBot && item.reviewDecision == .changesRequested)
        )
    }

    private var badgeColor: Color {
        if item.hasFailingCI || item.hasMergeConflict || item.reviewDecision == .changesRequested {
            return Theme.pink
        }
        return Theme.amber
    }

    private var leadingIcon: (name: String, color: Color) {
        if item.isHandledPR {
            if item.state == .merged {
                return ("arrow.triangle.merge", Theme.violet)
            }
            return ("xmark.circle", Theme.dim)
        }
        if item.kind == .pr {
            let color: Color = item.isDraft ? Theme.dim : ((item.hasFailingCI || item.hasMergeConflict) ? Theme.pink : Theme.green)
            return ("arrow.triangle.pull", color)
        }
        return ("circle.inset.filled", accent)
    }

    var body: some View {
        let icon = leadingIcon
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: icon.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(icon.color)
                    .frame(width: 16)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        if item.isOpen && item.isExternalHumanPR {
                            Text(L.s("外部 PR", "External"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Color.black)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Theme.amber))
                        } else if item.isBot {
                            Text("bot")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Theme.dim)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Theme.field))
                        }
                        if item.isOpen && item.isDraft {
                            Text("Draft")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Theme.faint)
                        }
                        RichEntityText(
                            text: item.title,
                            fontSize: 12.5,
                            weight: highlightAttention ? .medium : .regular,
                            color: item.isHandledPR ? Theme.text.opacity(0.88) : Theme.text,
                            lineLimit: 1
                        )
                    }

                    HStack(spacing: 6) {
                        Text(showRepoPrefix ? "\(item.displayRepo(viewerLogin: viewerLogin)) #\(item.number)" : "#\(item.number)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(accent.opacity(0.85))
                        Text("@\(item.author)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.dim)

                        if item.isHandledPR {
                            if item.state == .merged {
                                statusTag(L.s("已合并", "Merged"), color: Theme.violet, soft: true)
                            } else {
                                statusTag(L.s("已关闭", "Closed"), color: Theme.dim, soft: true)
                            }
                        } else if item.kind == .pr {
                            ciBadge
                            if item.hasMergeConflict {
                                statusTag(L.s("冲突", "Conflict"), color: Theme.pink)
                            }
                            reviewBadge
                        }

                        ForEach(Array(item.labels.prefix(2)), id: \.self) { label in
                            Text(label)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(Theme.dim)
                                .lineLimit(1)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 0.5)
                                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.field))
                        }

                        if item.commentCount > 0 {
                            HStack(spacing: 2) {
                                Image(systemName: "bubble.right")
                                    .font(.system(size: 9))
                                Text("\(item.commentCount)")
                                    .monospacedDigit()
                            }
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.faint)
                        }

                        Spacer(minLength: 4)
                        Text(updatedLabel(item.activityDate))
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.faint)
                            .monospacedDigit()
                    }
                }
            }
            .padding(.vertical, 5.5)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hover ? Theme.hover : (highlightAttention ? badgeColor.opacity(0.05) : .clear))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(badgeColor.opacity(highlightAttention ? 0.22 : 0), lineWidth: 1)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(RightClickAction(action: onOpen))
        .onHover { hover = $0 }
        .help("\(item.url)\n\(L.s("左键或右键直达原链接", "Click or right-click to open on GitHub"))")
    }

    @ViewBuilder
    private var ciBadge: some View {
        switch item.ciState {
        case .failure:
            statusTag(L.s("CI 失败", "CI failed"), color: Theme.pink)
        case .pending:
            Circle().fill(Theme.amber).frame(width: 6, height: 6)
        case .success:
            Circle().fill(Theme.green).frame(width: 6, height: 6)
        case .neutral:
            EmptyView()
        }
    }

    @ViewBuilder
    private var reviewBadge: some View {
        if item.isDraft {
            EmptyView()
        } else if item.reviewDecision == .changesRequested {
            statusTag(L.s("需修改", "Changes req."), color: Theme.pink)
        } else if item.reviewRequestedForViewer || item.reviewDecision == .reviewRequired {
            statusTag(L.s("待审", "Needs review"), color: Theme.amber)
        } else if item.reviewDecision == .approved {
            statusTag(L.s("已批准", "Approved"), color: Theme.green, soft: true)
        }
    }

    private func statusTag(_ text: String, color: Color, soft: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(soft ? color.opacity(0.85) : color)
            .padding(.horizontal, 4.5)
            .padding(.vertical, 0.5)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(color.opacity(soft ? 0.10 : 0.15)))
            .lineLimit(1)
    }

    private func updatedLabel(_ date: Date) -> String {
        let sec = Int(max(0, Date().timeIntervalSince(date)))
        if sec < 3600 { return "\(max(1, sec / 60))m" }
        let hr = sec / 3600
        if hr < 24 { return "\(hr)h" }
        return "\(hr / 24)d"
    }
}
