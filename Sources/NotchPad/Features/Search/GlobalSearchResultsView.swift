import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Cross-tab grouped search results displayed when `search.scope == .allTabs` and query is non-empty.
struct GlobalSearchResultsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var search: SearchState
    @ObservedObject var obsidian: DiaryTaskState
    @ObservedObject var reminders: RemindersState
    @ObservedObject var calendar: CalendarState
    @ObservedObject var github: GitHubState
    @ObservedObject var notes: JotsState
    @ObservedObject var pipelineFiles: MarkdownPipelineState
    @ObservedObject var pins: PinState

    var body: some View {
        let query = search.query
        let sections = model.globalSearchSections(for: query)

        if sections.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(L.s("全部视图中未找到匹配「\(query.raw.trimmingCharacters(in: .whitespacesAndNewlines))」的条目。",
                         "No matches for “\(query.raw.trimmingCharacters(in: .whitespacesAndNewlines))” across any view."))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(2)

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
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.top, 12)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(sections) { section in
                        sectionHeader(section)
                        ForEach(section.hits) { hit in
                            GlobalSearchHitRow(
                                model: model,
                                hit: hit,
                                tabTitle: section.title,
                                onJump: { model.jumpToSearchResult(tabIndex: hit.tabIndex) }
                            )
                        }
                    }
                }
                .padding(.bottom, 6)
            }
            .scrollIndicators(.never)
        }
    }

    private func sectionHeader(_ section: GlobalSearchSection) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(section.accent)
                .frame(width: 6, height: 6)
            Text(section.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(section.accent)
            Text("\(section.hits.count)")
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.faint)
            Spacer()
            Button {
                model.jumpToSearchResult(tabIndex: section.tabIndex)
            } label: {
                Text(L.s("在「\(section.title)」中查看", "View in “\(section.title)”"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.dim)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.top, 9)
        .padding(.bottom, 3)
    }
}

private struct GlobalSearchHitRow: View {
    let model: AppModel
    let hit: GlobalSearchHit
    let tabTitle: String
    let onJump: () -> Void

    @State private var hover = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: hit.icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(hit.iconColor)
                .frame(width: 15)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if let badge = hit.badge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(hit.badgeColor.opacity(0.9))
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 0.5)
                            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(hit.badgeColor.opacity(0.14)))
                            .fixedSize()
                    }
                    RichEntityText(
                        text: hit.title,
                        fontSize: 12.5,
                        weight: hit.isPinned ? .medium : .regular,
                        color: hit.isDone ? Theme.dim : Theme.text,
                        strikethrough: hit.isDone,
                        strikethroughColor: Theme.faint,
                        lineLimit: 1
                    )
                }

                if let subtitle = hit.subtitle, !subtitle.isEmpty {
                    let parsedSub = InlineEntityParser.parse(subtitle)
                    if parsedSub.count == 1, case .fileName(let fn) = parsedSub[0] {
                        PathDisplayLabel(
                            rawPath: fn.name,
                            lineSuffix: fn.lineSuffix,
                            fontSize: 10.5,
                            directoryColor: Theme.faint,
                            fileColor: Theme.dim.opacity(0.88)
                        )
                    } else if parsedSub.count == 1, case .filePath(let fp) = parsedSub[0] {
                        PathDisplayLabel(
                            rawPath: fp.path,
                            lineSuffix: fp.lineSuffix,
                            fontSize: 10.5,
                            directoryColor: Theme.faint,
                            fileColor: Theme.dim.opacity(0.88)
                        )
                    } else {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.faint)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if hover, let openExternal = hit.openExternal {
                Button(action: openExternal) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(Theme.cyan.opacity(0.85))
                        .frame(width: 20, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L.s("直接打开原条目", "Open item directly"))
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(hover ? Theme.hover : .clear)
        )
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(perform: onJump)
        .contextMenu {
            Button(L.s("跳转到「\(tabTitle)」", "Go to “\(tabTitle)”"), action: onJump)
            if let openExternal = hit.openExternal {
                Button(L.s("直接打开", "Open directly"), action: openExternal)
            }
            EntityActionMenu.items(
                for: hit.title,
                model: model,
                allowWikiLinks: model.diarySource.isObsidian,
                onOpenWikiLink: model.diarySource.isObsidian ? { link in model.openObsidianWikiLink(link) } : nil
            )
        }
    }
}
