import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Self-observing update check button in the panel header.
/// Shows an amber badge dot when a newer GitHub release is available.
struct UpdateHeaderButton: View {
    let model: AppModel
    @ObservedObject var updates: UpdateState

    var body: some View {
        if let release = updates.availableRelease {
            Menu {
                Button(L.s("前往下载 \(release.tagName)", "Download \(release.tagName)")) {
                    updates.openReleasePage(collapse: model.collapse)
                }
                Button(L.s("重新检查更新", "Check Again")) {
                    updates.checkNow(userInitiated: true)
                }
                if updates.hasUnseenUpdate {
                    Divider()
                    Button(L.s("忽略此版本", "Dismiss This Version")) {
                        updates.dismissCurrentUpdate()
                    }
                }
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(updates.hasUnseenUpdate ? Theme.amber : Theme.dim)
                        .frame(width: 18, height: 18)
                    if updates.hasUnseenUpdate {
                        Circle()
                            .fill(Theme.amber)
                            .frame(width: 5, height: 5)
                            .offset(x: 1, y: -1)
                    }
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L.s("发现新版本 \(release.tagName)（当前 v\(updates.currentVersionString)）",
                      "Update available: \(release.tagName) (current v\(updates.currentVersionString))"))
        } else if updates.isChecking {
            Button {
                updates.checkNow(userInitiated: true)
            } label: {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.cyan)
                    .opacity(0.8)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(true)
            .help(L.s("正在检查更新…", "Checking for updates…"))
        }
    }
}
