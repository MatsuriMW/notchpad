import SwiftUI

extension View {
    // The alarm editor holds panel focus for its lifetime. Passive hints must stay in the panel.
    func reminderSchedule(
        isPresented: Binding<Bool>, model: AppModel, initialDate: Date? = nil,
        onSelect: @escaping (Date?) -> Void
    ) -> some View {
        popover(isPresented: isPresented, arrowEdge: .bottom) {
            ReminderSchedulePopover(model: model, initialDate: initialDate, onSelect: onSelect,
                                    onDismiss: { isPresented.wrappedValue = false })
        }
    }
}
