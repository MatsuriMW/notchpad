import SwiftUI

/// 内置设置面板：调整模块顺序与显示开关、全局唤醒快捷键、Obsidian 日记设置、日历追踪分类及通用偏好。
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
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.cyan)
                    Text(L.s("设置", "Settings"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.text)
                }
                Spacer()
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
                    SettingsModulesCard(model: model, github: github)
                    SettingsCaptureCard(model: model)
                    SettingsPipelineCard(model: model)
                    SettingsCalendarCard(model: model, calendar: calendar)
                    if model.githubRawTabIndex != nil {
                        SettingsGitHubCard(model: model, github: github)
                    }
                    SettingsGeneralCard(model: model)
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
