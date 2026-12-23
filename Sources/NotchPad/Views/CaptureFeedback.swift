import SwiftUI

/// Reusable controller for transient inline feedback messages under quick-capture inputs.
@MainActor
final class CaptureFeedbackState: ObservableObject {
    @Published private(set) var message: (text: String, color: Color)?
    private var dismissTask: Task<Void, Never>?

    func show(_ text: String, color: Color, durationMs: Int = 1400) {
        dismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.14)) {
            message = (text: text, color: color)
        }
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(durationMs))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                self.message = nil
            }
        }
    }

    func cancel() {
        dismissTask?.cancel()
        dismissTask = nil
    }
}

struct CaptureFeedbackRow: View {
    @ObservedObject var state: CaptureFeedbackState

    var body: some View {
        Group {
            if let feedback = state.message {
                HStack(spacing: 4) {
                    Circle().fill(feedback.color).frame(width: 4.5, height: 4.5)
                    Text(feedback.text)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(feedback.color.opacity(0.9))
                }
                .padding(.horizontal, 10)
                .transition(.opacity)
            }
        }
        .onDisappear { state.cancel() }
    }
}

struct InlineNoticeBanner: View {
    let text: String
    var color: Color = Theme.amber

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
    }
}
