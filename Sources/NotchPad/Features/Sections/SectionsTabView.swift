import SwiftUI

/// 原有纯提醒事项分段清单（向后兼容，复用 RemindersSectionsList）。
struct SectionsView: View {
    let model: AppModel
    @ObservedObject var search: SearchState
    let spec: TabSpec
    let index: Int

    private var sections: [ListSpec] { spec.sections ?? [] }

    var body: some View {
        VStack(spacing: 8) {
            if let pinned = spec.pinned {
                PinnedCard(model: model, fold: model.fold, spec: pinned, state: model.pinned[index], query: search.activeQuery)
            }
            if !sections.isEmpty {
                RemindersQuickInput(
                    model: model,
                    reminders: model.reminders,
                    spec: spec,
                    index: index,
                    showRemindersLabel: false
                )
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    RemindersSectionsList(
                        model: model,
                        reminders: model.reminders,
                        search: search,
                        fold: model.fold,
                        spec: spec,
                        index: index,
                        showDoneItems: true,
                        hasHeaderAbove: false
                    )
                }
            }
            .scrollIndicators(.never)
        }
    }
}
