import AppKit
import SwiftUI

/// Compact inline onboarding guide explaining how to obtain and store X OAuth 1.0a API credentials in macOS Keychain.
struct XSetupGuideBanner: View {
    var compact: Bool = false
    var onOpenSettings: (() -> Void)? = nil

    private static let portalURL = URL(string: "https://developer.x.com/en/portal/dashboard")!

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 6) {
            HStack(spacing: 6) {
                Image(systemName: "key.fill")
                    .font(.system(size: compact ? 10 : 10.5, weight: .semibold))
                    .foregroundStyle(Theme.cyan)
                Text(L.s("如何配置 X API 密钥", "How to set up X API keys"))
                    .font(.system(size: compact ? 11 : 11.5, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 4)
                Button {
                    NSWorkspace.shared.open(Self.portalURL)
                } label: {
                    HStack(spacing: 3) {
                        Text(L.s("打开 X 开发者后台", "X Developer Portal"))
                            .font(.system(size: 10, weight: .medium))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 8.5, weight: .semibold))
                    }
                    .foregroundStyle(Theme.cyan)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Theme.cyan.opacity(0.12)))
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 3) {
                guideStep("1", L.s(
                    "创建 App，在 User authentication settings 中将权限设为 Read and write。",
                    "Create an App and set permissions to Read and write in User authentication settings."
                ))
                guideStep("2", L.s(
                    "在 Keys and tokens 生成 4 项凭据：API Key、API Key Secret、Access Token、Access Token Secret。",
                    "In Keys and tokens, generate API Key, API Key Secret, Access Token, and Access Token Secret."
                ))
                guideStep("3", L.s(
                    "填入「设置 → 同步 → 发送到X」，密钥仅存入本机 macOS 钥匙串，不会写入 config.json。",
                    "Enter them in Settings → Sync → Post to X. Keys live strictly in macOS Keychain, never in config.json."
                ))
            }

            if let onOpenSettings {
                HStack {
                    Text(L.s("未配置时仍可正常编写、预览和复制草稿。", "Drafting, preview, and copy work without keys."))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.faint)
                    Spacer(minLength: 6)
                    Button(action: onOpenSettings) {
                        Text(L.s("去设置配置密钥", "Open Settings"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Theme.cyan))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 1)
            }
        }
        .padding(.horizontal, compact ? 9 : 10)
        .padding(.vertical, compact ? 7 : 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.field)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.7)
        )
    }

    private func guideStep(_ index: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 5) {
            Text("\(index).")
                .font(.system(size: compact ? 10 : 10.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.dim)
                .frame(width: 12, alignment: .leading)
            Text(text)
                .font(.system(size: compact ? 10 : 10.5))
                .foregroundStyle(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
