import AppKit
import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct TabBar: View {
    @ObservedObject var model: AppModel
    let narrow: Bool

    @State private var canScrollLeading = false
    @State private var canScrollTrailing = false
    @State private var hovering = false
    @State private var stepRequest = TabScrollStepRequest()

    var body: some View {
        let tabs = model.visibleTabs
        let compact = tabs.count >= 5 || narrow
        let spacing: CGFloat = (narrow && tabs.count >= 5) ? 7 : (compact ? 8.5 : 12)
        let fontSize: CGFloat = (narrow && tabs.count >= 5) ? 11 : (compact ? 11.5 : 12)

        ViewThatFits(in: .horizontal) {
            tabButtonsRow(tabs: tabs, spacing: spacing, fontSize: fontSize)
                .fixedSize(horizontal: true, vertical: false)

            HorizontalTabScrollContainer(
                tabs: tabs,
                selectedIndex: model.showingSettings ? -1 : model.tabIndex,
                model: model,
                spacing: spacing,
                fontSize: fontSize,
                stepRequest: stepRequest,
                onScrollStateChange: { leading, trailing in
                    if canScrollLeading != leading { canScrollLeading = leading }
                    if canScrollTrailing != trailing { canScrollTrailing = trailing }
                }
            )
            .overlay(alignment: .leading) {
                if canScrollLeading {
                    edgeFade(leading: true)
                }
            }
            .overlay(alignment: .trailing) {
                if canScrollTrailing {
                    edgeFade(leading: false)
                }
            }
            .onHover { hovering = $0 }
        }
    }

    @ViewBuilder
    private func edgeFade(leading: Bool) -> some View {
        ZStack(alignment: leading ? .leading : .trailing) {
            LinearGradient(
                colors: leading
                    ? [Color.black, Color.black.opacity(0)]
                    : [Color.black.opacity(0), Color.black],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 22)
            .allowsHitTesting(false)

            if hovering {
                Button {
                    stepRequest = TabScrollStepRequest(direction: leading ? -1 : 1)
                } label: {
                    Image(systemName: leading ? "chevron.left" : "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Theme.text.opacity(0.9))
                        .frame(width: 14, height: 18)
                        .background(Circle().fill(Color.black.opacity(0.72)))
                        .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 0.7))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(leading ? L.s("向左滚动标签", "Scroll tabs left") : L.s("向右滚动标签", "Scroll tabs right"))
            }
        }
    }

    private func tabButtonsRow(tabs: [TabSpec], spacing: CGFloat, fontSize: CGFloat) -> some View {
        TabButtonsRowView(
            tabs: tabs,
            selectedIndex: model.showingSettings ? -1 : model.tabIndex,
            model: model,
            spacing: spacing,
            fontSize: fontSize,
            onFramesChanged: nil
        )
    }
}

private struct TabScrollStepRequest: Equatable {
    let id = UUID()
    var direction: Int = 0
}

private struct TabItemFrameKey: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct TabButtonsRowView: View {
    let tabs: [TabSpec]
    let selectedIndex: Int
    @ObservedObject var model: AppModel
    let spacing: CGFloat
    let fontSize: CGFloat
    let onFramesChanged: (([Int: CGRect]) -> Void)?

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { i, tab in
                let on = selectedIndex == i
                Button {
                    model.selectTab(i)
                } label: {
                    HStack(spacing: 3.5) {
                        Text(tab.title)
                            .font(.system(size: fontSize, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? model.accent(i) : Theme.dim)
                            .lineLimit(1)
                            .fixedSize()
                        if tab.type == .github {
                            GitHubBadgeDot(github: model.github)
                        } else if tab.type == .calendar {
                            CalendarBadgeDot(calendar: model.calendar)
                        }
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: TabItemFrameKey.self,
                            value: [i: geo.frame(in: .named("tabScrollRow"))]
                        )
                    }
                )
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.trailing, 6)
        .coordinateSpace(name: "tabScrollRow")
        .onPreferenceChange(TabItemFrameKey.self) { frames in
            onFramesChanged?(frames)
        }
    }
}

/// Hosts the overflowing TabBar row inside an AppKit `NSScrollView` so vertical mouse-wheel
/// scrolling translates smoothly into horizontal motion while trackpad horizontal swipes keep native momentum.
private struct HorizontalTabScrollContainer: NSViewRepresentable {
    let tabs: [TabSpec]
    let selectedIndex: Int
    let model: AppModel
    let spacing: CGFloat
    let fontSize: CGFloat
    let stepRequest: TabScrollStepRequest
    let onScrollStateChange: (_ canLeading: Bool, _ canTrailing: Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onScrollStateChange: onScrollStateChange)
    }

    func makeNSView(context: Context) -> WheelRedirectingScrollView {
        let scrollView = WheelRedirectingScrollView()
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.horizontalScrollElasticity = .automatic
        scrollView.verticalScrollElasticity = .none
        scrollView.contentView.postsBoundsChangedNotifications = true

        let coordinator = context.coordinator
        let rootView = makeRowView(coordinator: coordinator)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        scrollView.documentView = hostingView
        coordinator.attach(scrollView: scrollView, hostingView: hostingView)
        coordinator.lastStepID = stepRequest.id
        coordinator.lastSelectedIndex = selectedIndex
        return scrollView
    }

    func updateNSView(_ nsView: WheelRedirectingScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onScrollStateChange = onScrollStateChange
        coordinator.hostingView?.rootView = makeRowView(coordinator: coordinator)
        coordinator.syncDocumentSize()

        if stepRequest.direction != 0 && stepRequest.id != coordinator.lastStepID {
            coordinator.lastStepID = stepRequest.id
            coordinator.stepScroll(direction: stepRequest.direction)
        }

        if selectedIndex != coordinator.lastSelectedIndex {
            coordinator.lastSelectedIndex = selectedIndex
            if selectedIndex >= 0 {
                coordinator.revealSelected(index: selectedIndex, animated: true)
            }
        }
        coordinator.reportScrollEdges()
        DispatchQueue.main.async { [weak coordinator] in
            coordinator?.syncDocumentSize()
            coordinator?.reportScrollEdges()
        }
    }

    static func dismantleNSView(_ nsView: WheelRedirectingScrollView, coordinator: Coordinator) {
        coordinator.detach()
    }

    private func makeRowView(coordinator: Coordinator) -> AnyView {
        AnyView(
            TabButtonsRowView(
                tabs: tabs,
                selectedIndex: selectedIndex,
                model: model,
                spacing: spacing,
                fontSize: fontSize,
                onFramesChanged: { [weak coordinator] frames in
                    coordinator?.updateTabFrames(frames)
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        )
    }

    @MainActor
    final class Coordinator {
        var onScrollStateChange: (_ canLeading: Bool, _ canTrailing: Bool) -> Void
        weak var scrollView: WheelRedirectingScrollView?
        weak var hostingView: NSHostingView<AnyView>?
        var lastStepID = UUID()
        var lastSelectedIndex = -1
        private var tabFrames: [Int: CGRect] = [:]
        private var needsInitialReveal = true
        private var boundsObserver: NSObjectProtocol?
        private var lastLeading: Bool?
        private var lastTrailing: Bool?

        init(onScrollStateChange: @escaping (_ canLeading: Bool, _ canTrailing: Bool) -> Void) {
            self.onScrollStateChange = onScrollStateChange
        }

        func attach(scrollView: WheelRedirectingScrollView, hostingView: NSHostingView<AnyView>) {
            self.scrollView = scrollView
            self.hostingView = hostingView
            scrollView.onLayoutChanged = { [weak self] in
                self?.syncDocumentSize()
                self?.reportScrollEdges()
            }
            boundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.reportScrollEdges()
                }
            }
        }

        func detach() {
            if let boundsObserver {
                NotificationCenter.default.removeObserver(boundsObserver)
                self.boundsObserver = nil
            }
        }

        func updateTabFrames(_ frames: [Int: CGRect]) {
            tabFrames = frames
            if needsInitialReveal, lastSelectedIndex >= 0, frames[lastSelectedIndex] != nil {
                needsInitialReveal = false
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.syncDocumentSize()
                    self.revealSelected(index: self.lastSelectedIndex, animated: false)
                    self.reportScrollEdges()
                }
            }
        }

        func syncDocumentSize() {
            guard let scrollView, let hostingView else { return }
            let clipSize = scrollView.contentView.bounds.size
            let measuredWidth = max(
                hostingView.fittingSize.width,
                tabFrames.values.map(\.maxX).max().map { $0 + 6 } ?? 0
            )
            let targetWidth = max(clipSize.width, ceil(measuredWidth))
            let targetHeight = max(clipSize.height, 1)
            let targetSize = CGSize(width: targetWidth, height: targetHeight)
            if abs(hostingView.frame.width - targetSize.width) > 0.5 ||
               abs(hostingView.frame.height - targetSize.height) > 0.5 {
                hostingView.setFrameSize(targetSize)
                hostingView.layoutSubtreeIfNeeded()
                let clampedX = TabBarScrollPolicy.clampedOffset(
                    Double(scrollView.contentView.bounds.origin.x),
                    contentWidth: Double(targetWidth),
                    viewportWidth: Double(clipSize.width)
                )
                if abs(CGFloat(clampedX) - scrollView.contentView.bounds.origin.x) > 0.5 {
                    scrollView.contentView.scroll(to: NSPoint(x: clampedX, y: 0))
                    scrollView.reflectScrolledClipView(scrollView.contentView)
                }
            }
        }

        func stepScroll(direction: Int) {
            guard let scrollView, let hostingView else { return }
            let current = Double(scrollView.contentView.bounds.origin.x)
            let next = TabBarScrollPolicy.stepOffset(
                current: current,
                direction: direction,
                viewportWidth: Double(scrollView.contentView.bounds.width),
                contentWidth: Double(hostingView.frame.width)
            )
            animateScroll(to: CGFloat(next), animated: true)
        }

        func revealSelected(index: Int, animated: Bool) {
            guard let scrollView, let hostingView, let frame = tabFrames[index] else { return }
            let target = TabBarScrollPolicy.revealOffset(
                currentOffset: Double(scrollView.contentView.bounds.origin.x),
                targetMinX: Double(frame.minX),
                targetMaxX: Double(frame.maxX),
                viewportWidth: Double(scrollView.contentView.bounds.width),
                contentWidth: Double(hostingView.frame.width),
                padding: 18
            )
            animateScroll(to: CGFloat(target), animated: animated)
        }

        private func animateScroll(to x: CGFloat, animated: Bool) {
            guard let scrollView else { return }
            let clipView = scrollView.contentView
            let target = NSPoint(x: x, y: 0)
            guard abs(clipView.bounds.origin.x - x) > 0.5 else { return }
            if animated {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.18
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    clipView.animator().setBoundsOrigin(target)
                } completionHandler: { [weak self] in
                    MainActor.assumeIsolated {
                        self?.scrollView?.reflectScrolledClipView(clipView)
                        self?.reportScrollEdges()
                    }
                }
            } else {
                clipView.scroll(to: target)
                scrollView.reflectScrolledClipView(clipView)
                reportScrollEdges()
            }
        }

        func reportScrollEdges() {
            guard let scrollView, let hostingView else { return }
            let offsetX = Double(scrollView.contentView.bounds.origin.x)
            let viewport = Double(scrollView.contentView.bounds.width)
            let content = Double(hostingView.frame.width)
            let leading = TabBarScrollPolicy.canScrollLeading(offsetX: offsetX, contentWidth: content, viewportWidth: viewport)
            let trailing = TabBarScrollPolicy.canScrollTrailing(offsetX: offsetX, contentWidth: content, viewportWidth: viewport)
            if lastLeading != leading || lastTrailing != trailing {
                lastLeading = leading
                lastTrailing = trailing
                onScrollStateChange(leading, trailing)
            }
        }
    }
}

private final class WheelRedirectingScrollView: NSScrollView {
    var onLayoutChanged: (() -> Void)?

    override func layout() {
        super.layout()
        onLayoutChanged?()
    }

    override func scrollWheel(with event: NSEvent) {
        if let delta = TabBarScrollPolicy.effectiveHorizontalWheelDelta(
            deltaX: Double(event.scrollingDeltaX),
            deltaY: Double(event.scrollingDeltaY),
            hasPreciseDeltas: event.hasPreciseScrollingDeltas
        ),
           let doc = documentView {
            let maxOffset = max(0, doc.frame.width - contentView.bounds.width)
            if maxOffset > 0.5 {
                let targetX = min(max(0, contentView.bounds.origin.x - CGFloat(delta)), maxOffset)
                contentView.scroll(to: NSPoint(x: targetX, y: 0))
                reflectScrolledClipView(contentView)
                return
            }
        }
        super.scrollWheel(with: event)
    }
}

/// 独立观察 GitHubState：后台轮询更新只重绘这颗 5×5 小点，不重绘整个 TabBar 或 PanelContent。
private struct GitHubBadgeDot: View {
    @ObservedObject var github: GitHubState

    var body: some View {
        if github.attentionCount > 0 {
            Circle()
                .fill(Theme.amber)
                .frame(width: 5, height: 5)
        }
    }
}

/// 独立观察 CalendarState：正在进行或 15 分钟内有日程时显示状态点。
private struct CalendarBadgeDot: View {
    @ObservedObject var calendar: CalendarState

    var body: some View {
        let summary = calendar.summary()
        if summary.needsAttentionDot {
            Circle()
                .fill(summary.ongoing != nil ? Theme.green : Theme.violet)
                .frame(width: 5, height: 5)
        }
    }
}
