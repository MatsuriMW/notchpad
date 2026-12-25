import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Settings card for panel size, UI language, launch at login, config editing, and presets.
struct SettingsGeneralCard: View {
    @ObservedObject var model: AppModel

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
                    optionPill(
                        title: L.s("小 · \(PanelSizePreset.small.dimensionsText)", "Small · \(PanelSizePreset.small.dimensionsText)"),
                        selected: model.activePanelSizePreset == .small
                    ) { model.setPanelSize(.small) }
                    optionPill(
                        title: L.s("大 · \(PanelSizePreset.large.dimensionsText)", "Large · \(PanelSizePreset.large.dimensionsText)"),
                        selected: model.activePanelSizePreset == .large
                    ) { model.setPanelSize(.large) }
                }

                HStack(spacing: 10) {
                    Text(L.s("界面语言", "Language"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.text.opacity(0.9))
                    Spacer()
                    optionPill(title: "中文", selected: L.zh) { model.setLanguage("zh") }
                    optionPill(title: "English", selected: !L.zh) { model.setLanguage("en") }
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

                    Menu {
                        ForEach(ConfigStore.presets, id: \.self) { name in
                            Button(ConfigStore.presetTitle(name)) { model.applyPreset(name) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 10))
                            Text(L.s("切换预设", "Switch Preset"))
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.dim)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.field))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()

                    Spacer()
                }
            }
        }
    }

    private func optionPill(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(selected ? Color.black : Theme.dim)
                .padding(.horizontal, 9)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(selected ? Theme.text.opacity(0.9) : Theme.field))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
