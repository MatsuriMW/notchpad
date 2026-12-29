import SwiftUI

/// 内置设置面板：按「模块 / 录入与日记 / 同步 / 通用」分段导航，避免卡片纵向堆叠超过面板高度。
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var calendar: CalendarState
    @ObservedObject var github: GitHubState

    init(model: AppModel) {
        self.model = model
        self.calendar = model.calendar
        self.github = model.github
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.cyan)
                    Text(L.s("设置", "Settings"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.text)
                }

                Spacer(minLength: 6)

                HStack(spacing: 4) {
                    ForEach(SettingsSection.allCases, id: \.self) { section in
                        let on = model.settingsSection == section
                        Button {
                            withAnimation(.easeOut(duration: 0.14)) {
                                model.settingsSection = section
                            }
                        } label: {
                            Text(sectionTitle(section))
                                .font(.system(size: 11, weight: on ? .semibold : .regular))
                                .foregroundStyle(on ? Color.black : Theme.dim)
                                .lineLimit(1)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(on ? Theme.cyan : Theme.field))
                                .fixedSize()
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 6)

                Button { model.showingSettings = false } label: {
                    Text(L.s("完成", "Done"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(Theme.text.opacity(0.92)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)

            ScrollView {
                VStack(spacing: 10) {
                    switch model.settingsSection {
                    case .modules:
                        SettingsModulesCard(model: model, github: github)
                        SettingsPipelineCard(model: model)
                    case .capture:
                        SettingsCaptureCard(model: model)
                    case .sync:
                        SettingsCalendarCard(model: model, calendar: calendar)
                        if model.githubRawTabIndex != nil {
                            SettingsGitHubCard(model: model, github: github)
                        }
                        SettingsThreadCard(model: model, composer: model.threadComposer)
                    case .general:
                        SettingsGeneralCard(model: model)
                        SettingsPresetsCard(model: model)
                    }
                }
                .padding(.bottom, 4)
            }
            .scrollIndicators(.never)
        }
        .onAppear {
            if model.calendarRawTabIndex != nil && calendar.state == .idle {
                Task { await calendar.connect() }
            }
        }
    }

    private func sectionTitle(_ section: SettingsSection) -> String {
        switch section {
        case .modules: return L.s("模块", "Modules")
        case .capture: return model.diarySource.isObsidian ? L.s("录入与日记", "Capture") : L.s("录入与备忘录", "Capture")
        case .sync: return L.s("同步", "Sync")
        case .general: return L.s("通用", "General")
        }
    }
}

/// Shared full-width card container for Settings sections.
struct SettingsCard<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5.5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.dim)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.dim)
            }
            content()
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Theme.field.opacity(0.8))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        )
    }
}
