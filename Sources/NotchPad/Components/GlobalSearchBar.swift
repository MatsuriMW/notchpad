import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Persistent global search bar mounted above the tab body so switching tabs preserves query and focus.
struct GlobalSearchBar: View {
    let model: AppModel
    @ObservedObject var search: SearchState
    let currentTabTitle: String
    let accent: Color
    let hasMultipleTabs: Bool

    @FocusState private var focused: Bool
    @State private var fieldID = UUID()
    @State private var focusRetryTask: Task<Void, Never>?

    var body: some View {
        let query = search.query
        let isActive = !query.isEmpty

        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isActive ? accent : Theme.dim)
                .frame(width: 14)

            TextField(
                "",
                text: $search.queryText,
                prompt: Text(search.scope == .allTabs
                    ? L.s("搜索全部视图…", "Search all views…")
                    : L.s("搜索「\(currentTabTitle)」…", "Search “\(currentTabTitle)”…"))
                    .foregroundColor(Theme.faint)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .focused($focused)
            .onChange(of: focused) { _, f in
                model.setFieldFocused(fieldID, f)
            }
            .onAppear {
                requestFocus()
            }
            .onChange(of: search.focusTick) { _, _ in
                requestFocus()
            }
            .onDisappear {
                focusRetryTask?.cancel()
                focusRetryTask = nil
                model.setFieldFocused(fieldID, false)
            }

            if !search.queryText.isEmpty {
                Button {
                    search.clear()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.faint)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("清空关键词", "Clear search"))
            }

            if isActive {
                SearchCountBadge(
                    model: model,
                    search: search,
                    obsidian: model.obsidian,
                    reminders: model.reminders,
                    calendar: model.calendar,
                    github: model.github,
                    notes: model.notes,
                    pipelineFiles: model.pipelineFiles,
                    pins: model.pins
                )
            }

            if hasMultipleTabs {
                HStack(spacing: 2) {
                    scopePill(title: L.s("当前", "Tab"), target: .currentTab, accent: accent)
                    scopePill(title: L.s("全部", "All"), target: .allTabs, accent: accent)
                }
                .padding(2)
                .background(Capsule().fill(Color.black.opacity(0.32)))
            }

            Button {
                model.closeGlobalSearch()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Theme.dim)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L.s("关闭搜索 (Esc)", "Close search (Esc)"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(minHeight: 30)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Theme.field)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(isActive ? accent.opacity(0.28) : Theme.hairline, lineWidth: 1)
                )
        )
    }

    private func scopePill(title: String, target: SearchScope, accent: Color) -> some View {
        let on = search.scope == target
        return Button {
            model.setSearchScope(target)
        } label: {
            Text(title)
                .font(.system(size: 10, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Color.black : Theme.dim)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2)
                .background(Capsule().fill(on ? accent : .clear))
                .lineLimit(1)
                .fixedSize()
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func requestFocus() {
        focusRetryTask?.cancel()
        DispatchQueue.main.async {
            guard model.expanded, search.isPresented, !model.showingSettings else { return }
            model.makeKey()
            focused = true
        }
        focusRetryTask = Task {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled,
                  model.expanded,
                  search.isPresented,
                  !model.showingSettings,
                  !focused,
                  !model.hasActiveInlineEdit
            else { return }
            model.makeKey()
            focused = true
        }
    }
}

/// Isolated observer so live match counts update without re-rendering the text field wrapper on every background poll.
private struct SearchCountBadge: View {
    @ObservedObject var model: AppModel
    @ObservedObject var search: SearchState
    @ObservedObject var obsidian: ObsidianState
    @ObservedObject var reminders: RemindersState
    @ObservedObject var calendar: CalendarState
    @ObservedObject var github: GitHubState
    @ObservedObject var notes: NotesState
    @ObservedObject var pipelineFiles: MarkdownPipelineState
    @ObservedObject var pins: PinState

    var body: some View {
        let counts = model.searchCounts(for: search.query)
        let label = search.scope == .allTabs
            ? "\(counts.allMatched)"
            : "\(counts.currentMatched)/\(counts.currentTotal)"

        Text(label)
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(Theme.dim)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4)
    }
}

/// Shared empty state displayed in any view when an active search yields no matches.
struct SearchEmptyState: View {
    let model: AppModel
    @ObservedObject var search: SearchState
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L.s("在「\(model.tab.title)」中没有匹配「\(search.query.raw.trimmingCharacters(in: .whitespacesAndNewlines))」的条目。",
                     "No matches for “\(search.query.raw.trimmingCharacters(in: .whitespacesAndNewlines))” in “\(model.tab.title)”."))
                .font(.system(size: 12))
                .foregroundStyle(Theme.dim)
                .lineLimit(2)

            HStack(spacing: 8) {
                if model.visibleTabs.count > 1 {
                    Button {
                        model.setSearchScope(.allTabs)
                    } label: {
                        Text(L.s("搜索全部视图", "Search all views"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(accent))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    search.clear()
                } label: {
                    Text(L.s("清空搜索", "Clear search"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.dim)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(Theme.field))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.top, 12)
    }
}
