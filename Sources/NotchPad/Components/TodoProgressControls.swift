import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

func todoProgressColor(_ percent: Int) -> Color {
    switch TodoProgress.tone(for: percent) {
    case .zero: return Theme.dim
    case .inProgress: return Theme.cyan
    case .complete: return Theme.green
    }
}

/// Single concise right-click menu item that opens the inline draggable progress slider.
struct TodoProgressMenu: View {
    let currentProgress: Int?
    let onBeginAdjust: () -> Void

    var body: some View {
        Button(action: onBeginAdjust) {
            if let currentProgress {
                Text(L.s(
                    "设置进度（\(TodoProgress.formatted(currentProgress))）",
                    "Set Progress (\(TodoProgress.formatted(currentProgress)))"
                ))
            } else {
                Text(L.s("设置进度", "Set Progress"))
            }
        }
    }
}

/// Compact inline progress bar + percentage badge shown on Todo rows with progress set.
struct TodoProgressBadge: View {
    let progress: Int
    let onTap: () -> Void

    var body: some View {
        let clamped = TodoProgress.clamp(progress)
        let tint = todoProgressColor(clamped)
        let fillFraction = TodoProgress.fraction(clamped)

        Button(action: onTap) {
            HStack(spacing: 4) {
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Theme.field)
                        .frame(width: 22, height: 3.5)
                    if clamped > 0 {
                        Capsule()
                            .fill(tint)
                            .frame(width: max(2.5, 22 * fillFraction), height: 3.5)
                    }
                }
                Text(TodoProgress.formatted(clamped))
                    .font(.system(size: 9.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
            }
            .padding(.horizontal, 5.5)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(tint.opacity(0.11))
                    .overlay(Capsule().strokeBorder(tint.opacity(0.22), lineWidth: 0.6))
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(L.s(
            "点击拖动滑块调整进度（\(TodoProgress.formatted(clamped))）",
            "Click to drag slider and adjust progress (\(TodoProgress.formatted(clamped)))"
        ))
    }
}

/// Inline draggable dark-matte percentage slider kept inside the row for smooth 60fps adjustment.
struct TodoProgressInlineSlider: View {
    let currentProgress: Int?
    let onPreview: (Int) -> Void
    let onCommit: (Int?) -> Void
    let onDone: () -> Void

    @State private var livePercent: Int
    @State private var isDragging = false

    init(
        currentProgress: Int?,
        onPreview: @escaping (Int) -> Void,
        onCommit: @escaping (Int?) -> Void,
        onDone: @escaping () -> Void
    ) {
        self.currentProgress = currentProgress
        self.onPreview = onPreview
        self.onCommit = onCommit
        self.onDone = onDone
        _livePercent = State(initialValue: TodoProgress.clamp(currentProgress ?? 0))
    }

    var body: some View {
        let displayPercent = TodoProgress.clamp(isDragging ? livePercent : (currentProgress ?? livePercent))
        let tint = todoProgressColor(displayPercent)
        let fraction = TodoProgress.fraction(displayPercent)
        let thumbDiameter: CGFloat = isDragging ? 13.5 : 12

        HStack(spacing: 8) {
            Text(L.s("进度", "Progress"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.dim)

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let thumbX = width * fraction

                ZStack(alignment: .leading) {
                    // Subtle 0 / 25 / 50 / 75 / 100 reference ticks beneath track
                    ForEach(TodoProgress.presets, id: \.self) { tick in
                        Circle()
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 2.2, height: 2.2)
                            .position(
                                x: min(max(width * TodoProgress.fraction(tick), 1.5), max(width - 1.5, 1.5)),
                                y: geo.size.height / 2 + 7
                            )
                    }

                    // Background track
                    Capsule()
                        .fill(Theme.field)
                        .frame(height: 4)
                        .frame(maxWidth: .infinity)

                    // Filled active track
                    if displayPercent > 0 {
                        Capsule()
                            .fill(tint)
                            .frame(width: max(4, thumbX), height: 4)
                    }

                    // Draggable handle
                    Circle()
                        .fill(Color.white.opacity(0.95))
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .overlay(
                            Circle()
                                .strokeBorder(tint, lineWidth: 2)
                        )
                        .shadow(color: Color.black.opacity(0.45), radius: 2.5, y: 1)
                        .position(
                            x: min(max(thumbX, thumbDiameter / 2), max(width - thumbDiameter / 2, thumbDiameter / 2)),
                            y: geo.size.height / 2
                        )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let pct = TodoProgress.percent(fromFraction: value.location.x / width)
                            isDragging = true
                            livePercent = pct
                            onPreview(pct)
                        }
                        .onEnded { value in
                            let pct = TodoProgress.percent(fromFraction: value.location.x / width)
                            isDragging = false
                            livePercent = pct
                            onCommit(pct)
                        }
                )
            }
            .frame(height: 22)

            Text(TodoProgress.formatted(displayPercent))
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .frame(width: 34, alignment: .trailing)

            if currentProgress != nil || displayPercent > 0 {
                Button(L.s("清除", "Clear")) {
                    livePercent = 0
                    onCommit(nil)
                    onDone()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.pink.opacity(0.88))
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }

            Button(action: onDone) {
                Text(L.s("完成", "Done"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Theme.cyan))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.055))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(tint.opacity(0.32), lineWidth: 1)
                )
        )
        .padding(.leading, 26)
        .onChange(of: currentProgress) { _, next in
            if !isDragging, let next {
                livePercent = TodoProgress.clamp(next)
            }
        }
        .onDisappear {
            if isDragging {
                isDragging = false
                onCommit(livePercent)
            }
        }
    }
}
