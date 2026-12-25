import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Global search state shared across all views and the shell search bar.
@MainActor
final class SearchState: ObservableObject {
    @Published var isPresented = false
    @Published var queryText = ""
    @Published var scope: SearchScope = .currentTab
    @Published var focusTick = 0

    var query: SearchQuery { SearchQuery(queryText) }
    var isActive: Bool { isPresented && !query.isEmpty }
    var activeQuery: SearchQuery { isPresented ? query : SearchQuery("") }
    var showsGlobalResults: Bool { isPresented && scope == .allTabs && !query.isEmpty }

    func open(scope: SearchScope? = nil) {
        if let scope { self.scope = scope }
        isPresented = true
        focusTick += 1
    }

    func toggle() {
        if isPresented {
            close()
        } else {
            open()
        }
    }

    func clear() {
        queryText = ""
        focusTick += 1
    }

    func close() {
        isPresented = false
        queryText = ""
        scope = .currentTab
    }
}
