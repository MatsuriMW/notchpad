import SwiftUI

/// Isolated per-item expansion state so toggling one row never triggers parent list re-sorting or group rebuilds.
@MainActor
final class ItemFoldState: ObservableObject {
    @Published var expandedTaskChildren: Set<String> = []
    @Published var expandedOutlineNodes: Set<String> = []
    @Published var expandedLongTexts: Set<String> = []
    @Published var expandedFullOutlines: Set<String> = []

    func isChildrenExpanded(_ key: String) -> Bool {
        expandedTaskChildren.contains(key)
    }

    func toggleChildren(_ key: String) {
        if expandedTaskChildren.contains(key) {
            expandedTaskChildren.remove(key)
        } else {
            expandedTaskChildren.insert(key)
        }
    }

    func isOutlineNodeExpanded(taskKey: String, nodeID: String) -> Bool {
        expandedOutlineNodes.contains("\(taskKey)#\(nodeID)")
    }

    func toggleOutlineNode(taskKey: String, nodeID: String) {
        let composite = "\(taskKey)#\(nodeID)"
        if expandedOutlineNodes.contains(composite) {
            expandedOutlineNodes.remove(composite)
        } else {
            expandedOutlineNodes.insert(composite)
        }
    }

    func isLongTextExpanded(_ key: String) -> Bool {
        expandedLongTexts.contains(key)
    }

    func toggleLongText(_ key: String) {
        if expandedLongTexts.contains(key) {
            expandedLongTexts.remove(key)
        } else {
            expandedLongTexts.insert(key)
        }
    }

    func isFullOutlineExpanded(_ key: String) -> Bool {
        expandedFullOutlines.contains(key)
    }

    func toggleFullOutline(_ key: String) {
        if expandedFullOutlines.contains(key) {
            expandedFullOutlines.remove(key)
        } else {
            expandedFullOutlines.insert(key)
        }
    }
}

/// Scopes `ItemFoldState` observation strictly to the wrapped row so parent lists stay untouched on expand/collapse.
struct ItemFoldScope<Content: View>: View {
    @ObservedObject var itemFold: ItemFoldState
    @ViewBuilder let content: (ItemFoldState) -> Content

    var body: some View {
        content(itemFold)
    }
}

enum FoldDomain: String, CaseIterable {
    case todoGroups
    case githubRepos
    case doneDays
    case pipelineSections
    case pipelineGroups
    case sections
    case calendarDays
    case jotsDays
}

/// Centralized persistent fold/expand state shared across all views, surviving tab switches and panel close/reopen.
@MainActor
final class FoldState: ObservableObject {
    @Published private var collapsed: [FoldDomain: Set<String>] = [:]
    let itemFold = ItemFoldState()
    var expandedTaskChildren: Set<String> {
        get { itemFold.expandedTaskChildren }
        set { itemFold.expandedTaskChildren = newValue }
    }
    var expandedOutlineNodes: Set<String> {
        get { itemFold.expandedOutlineNodes }
        set { itemFold.expandedOutlineNodes = newValue }
    }
    var expandedLongTexts: Set<String> {
        get { itemFold.expandedLongTexts }
        set { itemFold.expandedLongTexts = newValue }
    }
    var expandedFullOutlines: Set<String> {
        get { itemFold.expandedFullOutlines }
        set { itemFold.expandedFullOutlines = newValue }
    }
    @Published var pinnedCardCollapsed: Bool = false {
        didSet { persistBool(pinnedCardCollapsed, key: "fold.pinnedCardCollapsed") }
    }
    @Published var showOverdue = false
    @Published var showEmptyCalendarDays: Bool = false {
        didSet { persistBool(showEmptyCalendarDays, key: "fold.showEmptyCalendarDays") }
    }

    private let persistEnabled: Bool

    init(demo: Bool = false) {
        self.persistEnabled = !demo
        guard persistEnabled else { return }
        let defaults = UserDefaults.standard
        for domain in FoldDomain.allCases {
            if let list = defaults.array(forKey: storageKey(domain)) as? [String], !list.isEmpty {
                collapsed[domain] = Set(list)
            }
        }
        pinnedCardCollapsed = defaults.bool(forKey: "fold.pinnedCardCollapsed")
        showEmptyCalendarDays = defaults.bool(forKey: "fold.showEmptyCalendarDays")
    }

    func isCollapsed(_ id: String, in domain: FoldDomain) -> Bool {
        collapsed[domain]?.contains(id) ?? false
    }

    func toggle(_ id: String, in domain: FoldDomain) {
        var set = collapsed[domain] ?? []
        if set.contains(id) {
            set.remove(id)
        } else {
            set.insert(id)
        }
        collapsed[domain] = set
        persistDomain(domain)
    }

    func collapseAll(_ ids: [String], in domain: FoldDomain) {
        guard !ids.isEmpty else { return }
        var set = collapsed[domain] ?? []
        set.formUnion(ids)
        collapsed[domain] = set
        persistDomain(domain)
    }

    func expandAll(in domain: FoldDomain, ids: [String]? = nil) {
        guard var set = collapsed[domain], !set.isEmpty else { return }
        if let ids {
            set.subtract(ids)
        } else {
            set.removeAll()
        }
        collapsed[domain] = set
        persistDomain(domain)
    }

    func areAllCollapsed(_ ids: [String], in domain: FoldDomain) -> Bool {
        guard !ids.isEmpty else { return false }
        let set = collapsed[domain] ?? []
        return ids.allSatisfy { set.contains($0) }
    }

    func isChildrenExpanded(_ key: String) -> Bool {
        itemFold.isChildrenExpanded(key)
    }

    func toggleChildren(_ key: String) {
        itemFold.toggleChildren(key)
    }

    func isOutlineNodeExpanded(taskKey: String, nodeID: String) -> Bool {
        itemFold.isOutlineNodeExpanded(taskKey: taskKey, nodeID: nodeID)
    }

    func toggleOutlineNode(taskKey: String, nodeID: String) {
        itemFold.toggleOutlineNode(taskKey: taskKey, nodeID: nodeID)
    }

    func isLongTextExpanded(_ key: String) -> Bool {
        itemFold.isLongTextExpanded(key)
    }

    func toggleLongText(_ key: String) {
        itemFold.toggleLongText(key)
    }

    func isFullOutlineExpanded(_ key: String) -> Bool {
        itemFold.isFullOutlineExpanded(key)
    }

    func toggleFullOutline(_ key: String) {
        itemFold.toggleFullOutline(key)
    }

    private func storageKey(_ domain: FoldDomain) -> String {
        "fold.domain.\(domain.rawValue)"
    }

    private func persistDomain(_ domain: FoldDomain) {
        guard persistEnabled else { return }
        let list = Array(collapsed[domain] ?? []).sorted()
        UserDefaults.standard.set(list, forKey: storageKey(domain))
    }

    private func persistBool(_ value: Bool, key: String) {
        guard persistEnabled else { return }
        UserDefaults.standard.set(value, forKey: key)
    }
}
