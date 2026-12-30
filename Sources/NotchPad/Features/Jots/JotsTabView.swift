import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - 速记（备忘录，保留向后兼容）

struct JotsView: View {
    let model: AppModel
    @ObservedObject var notes: JotsState
    @ObservedObject var search: SearchState
    @ObservedObject var fold: FoldState
    let spec: TabSpec
    let index: Int

    @State private var draft = ""
    @State private var editorHeight: CGFloat = 22
    @State private var stamp: Date?

    init(model: AppModel, notes: JotsState, search: SearchState, spec: TabSpec, index: Int) {
        self.model = model
        self.notes = notes
        self.search = search
        self.fold = model.fold
        self.spec = spec
        self.index = index
    }

    var body: some View {
        let accent = model.accent(index)
        let folder = spec.folderName
        let allJots = notes.jots[folder] ?? []
        let query = search.activeQuery
        let jots = query.isEmpty ? allJots : allJots.filter { SearchMatcher.matches(jot: $0, query: query) }
        VStack(spacing: 8) {
            InputShell(alignment: .top) {
                Group {
                    if let stamp {
                        Text(Fmt.time.string(from: stamp))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    } else {
                        Circle()
                            .fill(accent)
                            .frame(width: 7, height: 7)
                    }
                }
                .foregroundStyle(accent)
                .frame(width: 40, height: 18, alignment: .leading)
                .padding(.top, 2)

                OutlineCaptureEditor(
                    model: model,
                    text: $draft,
                    measuredHeight: $editorHeight,
                    placeholder: spec.placeholder ?? L.s("想到什么，写下来，或点右边的话筒说出来",
                                                         "Jot it down, or click the mic to dictate"),
                    mode: .singleLineReturnSubmit,
                    allowShiftReturnNewline: true,
                    minHeight: 22,
                    maxHeight: 92,
                    focusTick: notes.focusTick,
                    onFocusChange: { focused in
                        if focused, draft.isEmpty { stamp = Date() }
                        if !focused, draft.isEmpty { stamp = nil }
                    },
                    primaryMenuTitle: L.s("记入备忘录", "Save to Notes"),
                    onPrimarySubmit: {
                        notes.add(draft, folder: folder)
                        draft = ""
                        editorHeight = 22
                        stamp = Date()
                    }
                )
                .frame(height: max(22, min(editorHeight, 92)))

                Button { notes.dictate(makeKey: model.makeKey) } label: {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(accent)
                        .frame(width: 22, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
                .help(L.s("语音输入（也可以直接按键盘上的 🎤 键）", "Dictate (or press the 🎤 key)"))
            }
            SourceGate(state: notes.state, what: L.s("备忘录", "Notes"), pane: .automation) {
                if jots.isEmpty {
                    if search.isActive {
                        SearchEmptyState(model: model, search: search, accent: accent)
                    } else {
                        Hint(text: notes.state == .ready
                             ? L.s("还没有记录。点上面，写一句或说一句。", "Nothing yet. Click above to write or dictate.")
                             : L.s("正在打开备忘录…", "Opening Notes…"))
                    }
                } else {
                    list(jots, folder: folder, accent: accent, query: query)
                }
            }
        }
    }

    private func list(_ jots: [Jot], folder: String, accent: Color, query: SearchQuery) -> some View {
        let cal = Calendar.current
        let groups = Dictionary(grouping: jots) { cal.startOfDay(for: $0.date) }
            .sorted { $0.key > $1.key }
        let dayIDs = groups.map { DayKeyPolicy.legacyFoldDayKey($0.key, calendar: cal) }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if groups.count > 1 && query.isEmpty {
                    HStack {
                        Spacer()
                        let allCollapsed = fold.areAllCollapsed(dayIDs, in: .jotsDays)
                        FoldAllToggleButton(allCollapsed: allCollapsed) {
                            if allCollapsed {
                                fold.expandAll(in: .jotsDays, ids: dayIDs)
                            } else {
                                fold.collapseAll(dayIDs, in: .jotsDays)
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                }
                ForEach(Array(groups.enumerated()), id: \.element.key) { idx, entry in
                    let day = entry.key
                    let items = entry.value
                    let dayID = dayIDs[idx]
                    let collapsed = query.isEmpty && fold.isCollapsed(dayID, in: .jotsDays)
                    CollapsibleGroupHeader(
                        title: Fmt.dayLabel(day),
                        countText: "\(items.count)",
                        titleColor: Theme.dim,
                        titleFont: .system(size: 10.5, weight: .semibold),
                        collapsed: collapsed,
                        topPadding: idx == 0 ? 4 : 8,
                        bottomPadding: 2,
                        onToggle: { fold.toggle(dayID, in: .jotsDays) }
                    )
                    if !collapsed {
                        ForEach(items) { jot in
                            JotRow(model: model, fold: fold, jot: jot, accent: accent, open: { notes.open(jot, collapse: model.collapse) },
                                   delete: { notes.delete(jot, folder: folder) })
                        }
                    }
                }
            }
        }
        .scrollIndicators(.never)
    }
}

struct JotRow: View {
    let model: AppModel
    let fold: FoldState
    let jot: Jot
    let accent: Color
    let open: () -> Void
    let delete: () -> Void

    @State private var hover = false

    private var expandKey: String { "jot:\(jot.id)" }
    private var isLong: Bool { OutlineMarkdownFormatter.isLongSingleBlock(jot.text) }

    var body: some View {
        ItemFoldScope(itemFold: fold.itemFold) { itemFold in
            let isExpanded = isLong && itemFold.isLongTextExpanded(expandKey)
            HStack(alignment: .top, spacing: 10) {
                Text(Fmt.time.string(from: jot.date))
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(accent.opacity(0.75))
                    .frame(width: 40, alignment: .leading)
                    .padding(.top, 1)
                RichEntityText(
                    text: isExpanded ? jot.text : jot.headline,
                    fontSize: 13,
                    color: Theme.text,
                    lineLimit: isExpanded ? nil : 2
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                if isLong {
                    LongTextDisclosureBadge(expanded: isExpanded) {
                        itemFold.toggleLongText(expandKey)
                    }
                    .padding(.top, 1.5)
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hover ? Theme.hover : .clear))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .help(TaskRowTapHelp.label(canFold: isLong, isExpanded: isExpanded, canEdit: true))
            .taskRowTap(
                canFold: isLong,
                onToggleFold: { itemFold.toggleLongText(expandKey) },
                onEdit: open
            )
            .contextMenu {
                Button(L.s("在备忘录中打开", "Open in Notes"), action: open)
                EntityActionMenu.items(
                    for: jot.text,
                    model: model,
                    allowWikiLinks: model.diarySource.isObsidian,
                    leadingDivider: true,
                    trailingDivider: true,
                    onOpenWikiLink: model.diarySource.isObsidian ? { link in model.openObsidianWikiLink(link) } : nil
                )
                Button(L.s("删除（移到最近删除）", "Delete (moves to Recently Deleted)"), role: .destructive, action: delete)
            }
        }
    }
}
