import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

struct HorizonJump: Equatable {
    let id = UUID()
    let day: Date
}

struct HorizonDayBrowser<Content: View>: View {
    let snapshot: HorizonStripSnapshot?
    let boundary: DayBoundary
    let accent: Color
    let fold: FoldState
    let domain: FoldDomain
    var jump: HorizonJump? = nil
    @ViewBuilder let content: (Date?, ScrollViewProxy) -> Content

    @State private var selectedID: String?

    var body: some View {
        let selected = snapshot?.bins.first { $0.id == selectedID && $0.matches != 0 }
        ScrollViewReader { proxy in
            VStack(spacing: 5) {
                if let snapshot {
                    let bins = snapshot.bins
                    let initial = domain == .doneDays ? bins.last(where: { $0.matches != 0 }) : bins.first(where: { $0.matches != 0 })
                    HorizonStripCanvasView(snapshot: snapshot, accent: accent, boundary: boundary,
                                           selection: selected?.id ?? initial?.id) { bin in
                        if bin.matches == nil {
                            fold.expandAll(in: domain, ids: [DayKeyPolicy.legacyFoldDayKey(bin.day)])
                        }
                        selectedID = bin.id
                        // Empty and folded groups must participate in layout before scrolling.
                        DispatchQueue.main.async {
                            proxy.scrollTo(bin.id, anchor: .top)
                        }
                    }
                }
                content(selected?.day, proxy)
            }
            .onChange(of: jump) { _, value in
                guard let value else { return }
                let id = DayKeyPolicy.canonicalDayKey(value.day)
                selectedID = id
                DispatchQueue.main.async { proxy.scrollTo(id, anchor: .top) }
            }
        }
    }
}

private struct DayTop: PreferenceKey {
    static let defaultValue: Anchor<CGPoint>? = nil
    static func reduce(value: inout Anchor<CGPoint>?, nextValue: () -> Anchor<CGPoint>?) {
        value = nextValue() ?? value
    }
}

extension View {
    func horizonDay(_ day: Date, selected: Date?) -> some View {
        id(DayKeyPolicy.canonicalDayKey(day))
            .anchorPreference(key: DayTop.self, value: .top) { day == selected ? $0 : nil }
    }
}

/// Only add the space missing below the destination. The last day can then scroll to the top.
struct HorizonScrollView<Content: View>: View {
    let selected: Date?
    let proxy: ScrollViewProxy
    @ViewBuilder let content: () -> Content
    @State private var bottomSpace: CGFloat = 0

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                content()
                    .backgroundPreferenceValue(DayTop.self) { anchor in
                        if let anchor, let selected {
                            GeometryReader { list in
                                let space = max(0, viewport.size.height - (list.size.height - list[anchor].y))
                                Color.clear
                                    .onChange(of: space, initial: true) {
                                        guard bottomSpace != space else { return }
                                        bottomSpace = space
                                        if space > 0 {
                                            DispatchQueue.main.async {
                                                proxy.scrollTo(DayKeyPolicy.canonicalDayKey(selected), anchor: .top)
                                            }
                                        }
                                    }
                            }
                        }
                    }
                    .padding(.bottom, selected == nil ? 0 : bottomSpace)
            }
            .scrollIndicators(.never)
        }
    }
}
