import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Settings card for panel size, UI language, recording shield, launch at login, release updates, config editing, and presets.
struct SettingsGeneralCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updates: UpdateState
    @ObservedObject var cue: RecordingCueState

    init(model: AppModel) {
        self.model = model
        self.updates = model.updates
        self.cue = model.recordingCue
    }

    var body: some View {
        SettingsCard(title: L.s("通用与高级配置", "General & Advanced"), icon: "gearshape") {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.s("面板尺寸", "Panel Size"))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.text.opacity(0.9))
                        if let customText = model.customPanelDimensionsText {
                            Text(L.s("当前使用 config.json 自定义尺寸 \(customText)", "Using custom config.json size \(customText)"))
                                .font(.system(size: 10))
                                .monospacedDigit()
                                .foregroundStyle(Theme.faint)
                        }
                    }
                    Spacer()
                    SelectablePill(
                        title: L.s("小 · \(PanelSizePreset.small.dimensionsText)", "Small · \(PanelSizePreset.small.dimensionsText)"),
                        selected: model.activePanelSizePreset == .small,
                        horizontalPadding: 9
                    ) { model.setPanelSize(.small) }
                    SelectablePill(
                        title: L.s("大 · \(PanelSizePreset.large.dimensionsText)", "Large · \(PanelSizePreset.large.dimensionsText)"),
                        selected: model.activePanelSizePreset == .large,
                        horizontalPadding: 9
                    ) { model.setPanelSize(.large) }
                }

                HStack(spacing: 10) {
                    Text(L.s("界面语言", "Language"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.text.opacity(0.9))
                    Spacer()
                    SelectablePill(title: "中文", selected: L.zh, horizontalPadding: 9) { model.setLanguage("zh") }
                    SelectablePill(title: "English", selected: !L.zh, horizontalPadding: 9) { model.setLanguage("en") }
                }

                HStack(spacing: 10) {
                    Text(L.s("开机时启动", "Launch at Login"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.text.opacity(0.9))
                    Spacer()
                    Toggle("", isOn: Binding(get: { LoginItem.enabled }, set: { LoginItem.set($0) }))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }

                Divider().overlay(Theme.hairline)

                recordingShieldRow

                Divider().overlay(Theme.hairline)

                updateRow

                Divider().overlay(Theme.hairline)

                HStack(spacing: 8) {
                    Button { model.editConfig() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 10))
                            Text(L.s("编辑 config.json…", "Edit config.json…"))
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.text.opacity(0.88))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.field))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer()
                }
            }
        }
    }

    private var recordingShieldRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(L.s("演示 / 录制免打扰锁", "Presentation / Recording Shield"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.text.opacity(0.9))
                Spacer()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { cue.shieldEnabled },
                        set: { cue.setShield($0) }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
            Text(L.s(
                "开启后禁用顶部悬停展开防穿帮，并尝试将窗口设为采集隐身（sharingType = .none）。注意：macOS 14+ ScreenCaptureKit 在部分全屏采集模式下可能忽略此属性，请以禁用悬停作为硬保险，录屏前建议试录 3 秒确认。",
                "Disables top-edge hover expansion and requests sharingType = .none. Note: macOS 14+ ScreenCaptureKit may ignore sharingType in some full-screen captures; treat hover-blocking as the hard safeguard and run a 3s test recording."
            ))
            .font(.system(size: 9.5))
            .foregroundStyle(Theme.faint)
            Text("URL Scheme: notchpad://shield?enabled=toggle")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(Theme.dim.opacity(0.85))
        }
    }

    private var updateRow: some View {
        let caption = updateCaption()
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(L.s("版本与更新", "Version & Updates"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.text.opacity(0.9))
                    Text("v\(updates.currentVersionString)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Theme.faint)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Theme.field))
                }
                Text(caption.text)
                    .font(.system(size: 10))
                    .foregroundStyle(caption.color)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)

            if let release = updates.availableRelease {
                Button {
                    updates.openReleasePage(collapse: model.collapse)
                } label: {
                    Text(L.s("前往下载 \(release.tagName)", "Download \(release.tagName)"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Theme.amber))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Button {
                updates.checkNow(userInitiated: true)
            } label: {
                Text(updates.isChecking ? L.s("检查中…", "Checking…") : L.s("检查更新", "Check Updates"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(updates.isChecking ? Theme.faint : Theme.text.opacity(0.88))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.field))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(updates.isChecking)
        }
    }

    private func updateCaption() -> (text: String, color: Color) {
        switch updates.status {
        case .checking:
            return (L.s("正在检查 GitHub Releases…", "Checking GitHub Releases…"), Theme.cyan)
        case .available(let info):
            return (L.s("发现新版本 \(info.tagName)", "Update available: \(info.tagName)"), Theme.amber)
        case .upToDate:
            return (L.s("当前已是最新版本", "You're up to date"), Theme.green)
        case .failed(let msg):
            return (msg, Theme.amber)
        case .idle:
            return (L.s("点击检查是否有新的 Release 版本", "Check GitHub Releases for newer builds"), Theme.faint)
        }
    }
}
