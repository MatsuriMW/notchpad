import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct HorizonStripCanvasView: View {
    let snapshot: HorizonStripSnapshot
    let accent: Color
    let boundary: DayBoundary
    let selection: String?
    let onSelect: (HorizonDayBin) -> Void

    @State private var hover: Int?

    private var rail: CGFloat { snapshot.bins.contains { $0.reminderCount > 0 && !$0.remindersOnly } ? 7 : 0 }

    var body: some View {
        GeometryReader { geo in
            let layout = HorizonStripLayout(width: geo.size.width, count: snapshot.bins.count)
            Canvas { context, _ in
                draw(&context, layout: layout)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point): hover = layout.binIndex(at: point.x)
                case .ended: hover = nil
                }
            }
            .onTapGesture { point in
                guard let i = layout.binIndex(at: point.x) else { return }
                let bin = snapshot.bins[i]
                if bin.matches != 0 { onSelect(bin) }
            }
            .overlay(alignment: .topLeading) {
                if let hover, snapshot.bins.indices.contains(hover) {
                    HorizonStripTooltipOverlay(
                        bin: snapshot.bins[hover],
                        anchored: snapshot.anchors.contains { ($0.first...$0.last).contains(hover) },
                        x: Double(hover) * layout.stride + layout.binWidth / 2,
                        width: geo.size.width
                    )
                    .offset(y: geo.size.height + 3)
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(height: 32 + rail)
        .zIndex(1)
        .accessibilityLabel(L.s("按天查看", "Browse by day"))
        .accessibilityAdjustableAction { direction in
            let bins = snapshot.bins.filter { $0.matches != 0 }
            guard !bins.isEmpty else { return }
            let index = bins.firstIndex { $0.id == selection } ?? 0
            onSelect(bins[min(max(index + (direction == .increment ? 1 : -1), 0), bins.count - 1)])
        }
        .accessibilityValue(snapshot.bins.first { $0.id == selection }.map { bin in
            HorizonStripTooltipOverlay.summary(bin, anchored: snapshot.anchors.contains { span in
                snapshot.bins[span.first].day <= bin.day && bin.day <= snapshot.bins[span.last].day
            })
        } ?? "")
    }

    private func draw(_ context: inout GraphicsContext, layout: HorizonStripLayout) {
        let count = layout.count
        let step = count <= 7 ? 1 : Int(ceil(Double(count) / 6))
        let width = layout.binWidth
        let radius = min(3, width / 6)
        let railHeight = rail
        context.translateBy(x: 0, y: railHeight)
        for (i, bin) in snapshot.bins.enumerated() {
            let x = Double(i) * layout.stride
            let dim = bin.matches == 0
            let hit = bin.matches.map { $0 > 0 } ?? false
            let selected = selection == bin.id && !dim
            let track = CGRect(x: x, y: 0, width: width, height: 16)
            if railHeight > 0, bin.reminderCount > 0 {
                let size = min(4, width)
                let dots = min(bin.reminderCount, 5, max(1, Int(width / 6)))
                for index in 0..<dots {
                    let center = track.midX + (CGFloat(index) - CGFloat(dots - 1) / 2) * 6
                    let dot = CGRect(x: center - size / 2, y: -6, width: size, height: 4)
                    context.fill(Path(ellipseIn: dot), with: .color(Theme.amber.opacity(dim ? 0.25 : 1)))
                }
            }
            let back = hover == i || selected ? accent.opacity(0.22) : Theme.hairline
            context.fill(Path(roundedRect: track, cornerRadius: radius), with: .color(back))
            if bin.heightRatio > 0 {
                let height = bin.heightRatio * (bin.busyMinutes == nil ? 16 : 13)
                let rect = CGRect(x: x, y: 16 - height, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: min(1.5, radius)),
                             with: .color(accent.opacity(dim ? 0.22 : (hit || selected || hover == i ? 1 : 0.72))))
            }
            if hit {
                let size = min(4, width)
                context.fill(Path(ellipseIn: CGRect(x: track.midX - size / 2, y: 3, width: size, height: 4)),
                             with: .color(Theme.text))
            }
            if selected {
                let length = min(22, width)
                context.fill(Path(CGRect(x: track.midX - length / 2, y: 30.5, width: length, height: 1.5)), with: .color(accent))
            }
            guard i % step == step / 2 && i + step / 2 < count else { continue }
            let short = Fmt.shortMonthDay.string(from: bin.day)
            let label = count <= 7 && width >= 64 ? Fmt.dayLabel(bin.day, boundary: boundary) : short
            let text = Text(label).font(.system(size: 10, weight: selected || hit ? .semibold : .regular))
                .foregroundColor(dim ? Theme.faint : (selected || hit ? accent : Theme.dim))
            context.draw(text, at: CGPoint(x: track.midX, y: 23.5))
        }
        for span in snapshot.anchors {
            let rect = CGRect(x: Double(span.first) * layout.stride, y: 0,
                              width: Double(span.last - span.first) * layout.stride + width, height: 2)
            let searching = snapshot.bins[span.first].matches != nil
            context.fill(Path(roundedRect: rect, cornerRadius: min(1, radius)), with: .color(Theme.amber.opacity(searching ? 0.5 : 0.95)))
        }
    }
}
