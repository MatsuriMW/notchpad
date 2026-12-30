import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Borderless, subtly dimensional matte full-row progress background (`0%...100%`) behind Todo rows.
struct TodoRowProgressBackground: View {
    let progress: Int?
    let isPinned: Bool
    let isHovered: Bool
    var activeColor: Color = Theme.taskTodo
    var isHandleHovered: Bool = false
    var isDragging: Bool = false
    var cornerRadius: CGFloat = 8

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if let progress {
            let clamped = TodoProgress.clamp(progress)
            let tint = todoProgressColor(clamped, activeColor: activeColor)
            let showsEdge = TodoProgress.showsEdgeIndicator(for: clamped)
            let showEdgeElement = showsEdge || isDragging
            let rowActive = isHovered || isHandleHovered || isDragging
            let edgeActive = isHandleHovered || isDragging
            let edgeWidth: CGFloat = isDragging ? 2.5 : (isHandleHovered ? 2.0 : 1.5)

            GeometryReader { geo in
                let width = max(geo.size.width, 0)
                let fillW = CGFloat(TodoProgress.fillWidth(for: clamped, in: Double(width)))
                let edgeX = min(max(fillW - edgeWidth / 2, 0), max(0, width - edgeWidth))
                let shadowW = min(6, max(0, width - fillW))

                ZStack(alignment: .leading) {
                    // Sculpted full-width matte track (no top/bottom stroke dividers).
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(rowActive ? 0.072 : 0.052), location: 0.0),
                            .init(color: Color.white.opacity(rowActive ? 0.044 : 0.030), location: 0.5),
                            .init(color: Color.white.opacity(rowActive ? 0.022 : 0.014), location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    if isPinned {
                        LinearGradient(
                            colors: [Theme.amber.opacity(0.075), Theme.amber.opacity(0.015)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }

                    // Filled progress body with restrained overhead bevel and lower depth falloff.
                    if fillW > 0 {
                        ZStack(alignment: .leading) {
                            LinearGradient(
                                stops: [
                                    .init(color: tint.opacity(rowActive ? 0.27 : 0.23), location: 0.0),
                                    .init(color: tint.opacity(rowActive ? 0.21 : 0.17), location: 0.42),
                                    .init(color: tint.opacity(rowActive ? 0.11 : 0.08), location: 1.0),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )

                            LinearGradient(
                                colors: [Color.white.opacity(rowActive ? 0.08 : 0.055), .clear],
                                startPoint: .top,
                                endPoint: UnitPoint(x: 0.5, y: 0.42)
                            )

                            LinearGradient(
                                colors: [.clear, Color.black.opacity(0.26)],
                                startPoint: UnitPoint(x: 0.5, y: 0.68),
                                endPoint: .bottom
                            )

                            if showEdgeElement {
                                HStack(spacing: 0) {
                                    Spacer(minLength: 0)
                                    LinearGradient(
                                        colors: [.clear, tint.opacity(edgeActive ? 0.20 : 0.10)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                    .frame(width: min(fillW, 18))
                                }
                            }
                        }
                        .frame(width: fillW)
                    }

                    // Soft step shadow cast just to the right of the filled surface.
                    if showEdgeElement && fillW > 0 && shadowW > 0 {
                        LinearGradient(
                            colors: [Color.black.opacity(0.42), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: shadowW)
                        .offset(x: fillW)
                    }

                    // Vertically shaded progress edge line + subtle hover/drag grip capsule.
                    if showEdgeElement {
                        ZStack {
                            Rectangle()
                                .fill(edgeLineGradient(tint: tint))
                                .frame(width: edgeWidth)

                            if edgeActive {
                                Capsule()
                                    .fill(Color.white.opacity(isDragging ? 0.95 : 0.82))
                                    .frame(width: 3, height: 12)
                                    .shadow(color: tint.opacity(0.5), radius: 3)
                            }
                        }
                        .frame(width: edgeWidth, height: geo.size.height)
                        .offset(x: edgeX)
                    }
                }
            }
            .clipShape(shape)
        } else {
            shape
                .fill(isHovered ? Theme.hover : (isPinned ? Theme.amber.opacity(0.05) : .clear))
                .overlay(
                    shape.strokeBorder(Theme.amber.opacity(isPinned ? 0.22 : 0), lineWidth: 1)
                )
        }
    }

    private func edgeLineGradient(tint: Color) -> LinearGradient {
        let stops: [Gradient.Stop]
        if isDragging {
            stops = [
                .init(color: tint.opacity(1.0), location: 0.0),
                .init(color: tint.opacity(0.94), location: 0.5),
                .init(color: tint.opacity(0.76), location: 1.0),
            ]
        } else if isHandleHovered {
            stops = [
                .init(color: tint.opacity(0.95), location: 0.0),
                .init(color: tint.opacity(0.85), location: 0.5),
                .init(color: tint.opacity(0.62), location: 1.0),
            ]
        } else {
            stops = [
                .init(color: tint.opacity(0.68), location: 0.0),
                .init(color: tint.opacity(0.52), location: 0.5),
                .init(color: tint.opacity(0.28), location: 1.0),
            ]
        }
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }
}

/// Narrow `12pt` drag strip anchored to the row's progress edge line without blocking adjacent controls.
struct TodoRowProgressEdgeHandle: View {
    let progress: Int?
    let coordinateSpaceName: String
    let enabled: Bool
    @Binding var isHandleHovered: Bool
    @Binding var isDragging: Bool
    let onDragStart: () -> Void
    let onPreview: (Int) -> Void
    let onCommit: (Int) -> Void
    let onDragEnd: () -> Void

    @State private var dragStartPercent: Int?
    @State private var latestDragPercent: Int?
    @State private var cursorPushed = false

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 0)
            let current = latestDragPercent ?? progress
            if enabled,
               let current,
               isDragging || TodoProgress.isEdgeHandleInteractive(for: current, in: Double(width)) {
                let fillX = CGFloat(TodoProgress.fillWidth(for: current, in: Double(width)))
                let centerX = min(max(fillX, 6), max(width - 6, 6))

                Color.clear
                    .frame(width: 12, height: geo.size.height)
                    .contentShape(Rectangle())
                    .position(x: centerX, y: geo.size.height / 2)
                    .onHover { hovering in
                        isHandleHovered = hovering
                        syncCursor(active: hovering || isDragging)
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .named(coordinateSpaceName))
                            .onChanged { value in
                                let start: Int
                                if let dragStartPercent {
                                    start = dragStartPercent
                                } else {
                                    start = TodoProgress.clamp(progress ?? current)
                                    dragStartPercent = start
                                    isDragging = true
                                    onDragStart()
                                }
                                syncCursor(active: true)
                                let next = TodoProgress.draggedPercent(
                                    startPercent: start,
                                    deltaX: Double(value.translation.width),
                                    in: Double(width)
                                )
                                latestDragPercent = next
                                onPreview(next)
                            }
                            .onEnded { value in
                                let start = dragStartPercent ?? TodoProgress.clamp(progress ?? current)
                                let finalPercent = TodoProgress.draggedPercent(
                                    startPercent: start,
                                    deltaX: Double(value.translation.width),
                                    in: Double(width)
                                )
                                dragStartPercent = nil
                                latestDragPercent = nil
                                isDragging = false
                                onCommit(finalPercent)
                                onDragEnd()
                                let stillInteractive = TodoProgress.isEdgeHandleInteractive(for: finalPercent, in: Double(width))
                                if !stillInteractive {
                                    isHandleHovered = false
                                }
                                syncCursor(active: stillInteractive && isHandleHovered)
                            }
                    )
                    .onDisappear {
                        if !isDragging {
                            isHandleHovered = false
                            syncCursor(active: false)
                        }
                    }
            }
        }
        .onChange(of: enabled) { _, nextEnabled in
            if !nextEnabled {
                finishAndReset(commitPending: true)
            }
        }
        .onDisappear {
            finishAndReset(commitPending: true)
        }
    }

    private func finishAndReset(commitPending: Bool) {
        if isDragging {
            if commitPending, let pending = latestDragPercent {
                onCommit(pending)
            }
            onDragEnd()
        }
        isHandleHovered = false
        isDragging = false
        dragStartPercent = nil
        latestDragPercent = nil
        syncCursor(active: false)
    }

    private func syncCursor(active: Bool) {
        if active && !cursorPushed {
            NSCursor.resizeLeftRight.push()
            cursorPushed = true
        } else if !active && cursorPushed {
            NSCursor.pop()
            cursorPushed = false
        }
    }
}

/// Isolates `TodoProgressState` observation to the row's progress background and drag strip.
struct TodoRowProgressContainer<Content: View>: View {
    let pinKey: String
    @ObservedObject var todoProgress: TodoProgressState
    let isPinned: Bool
    let isHovered: Bool
    let activeColor: Color
    var handleEnabled: Bool = true
    var cornerRadius: CGFloat = 8
    @Binding var isHandleHovered: Bool
    @Binding var isDragging: Bool
    @ViewBuilder let content: () -> Content

    private static var trackSpace: String { "todoRowProgressTrack" }

    var body: some View {
        let progress = todoProgress.progress(for: pinKey)
        content()
            .coordinateSpace(name: Self.trackSpace)
            .background(
                TodoRowProgressBackground(
                    progress: progress,
                    isPinned: isPinned,
                    isHovered: isHovered,
                    activeColor: activeColor,
                    isHandleHovered: isHandleHovered,
                    isDragging: isDragging,
                    cornerRadius: cornerRadius
                )
            )
            .overlay {
                if progress != nil {
                    TodoRowProgressEdgeHandle(
                        progress: progress,
                        coordinateSpaceName: Self.trackSpace,
                        enabled: handleEnabled,
                        isHandleHovered: $isHandleHovered,
                        isDragging: $isDragging,
                        onDragStart: { todoProgress.beginDrag(for: pinKey) },
                        onPreview: { pct in todoProgress.previewProgress(pct, for: pinKey) },
                        onCommit: { pct in todoProgress.commitProgress(pct, for: pinKey) },
                        onDragEnd: { todoProgress.endDrag(for: pinKey) }
                    )
                }
            }
    }
}

/// Isolates `TodoProgressState` observation for the compact percentage badge.
struct TodoRowProgressBadgeSlot: View {
    let pinKey: String
    @ObservedObject var todoProgress: TodoProgressState
    let activeColor: Color
    let isDragging: Bool

    var body: some View {
        if let progress = todoProgress.progress(for: pinKey) {
            TodoProgressBadge(
                progress: progress,
                activeColor: activeColor,
                isDragging: isDragging
            ) { value in
                todoProgress.setProgress(value, for: pinKey)
            }
        }
    }
}
