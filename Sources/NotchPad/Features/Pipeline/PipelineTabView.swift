import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

// MARK: - 流水线（Ideas）

struct PipelineView: View {
    let model: AppModel
    @ObservedObject var reminders: RemindersState
    @ObservedObject var search: SearchState
    @ObservedObject var fold: FoldState
    let spec: TabSpec
    let index: Int

    @State private var draft = ""

    init(model: AppModel, reminders: RemindersState, search: SearchState, spec: TabSpec, index: Int) {
        self.model = model
        self.reminders = reminders
        self.search = search
        self.fold = model.fold
        self.spec = spec
        self.index = index
    }

    private var stages: [ListSpec] { spec.stages ?? [] }
    private var doneTitle: String { spec.doneTitle ?? L.s("完成", "Done") }
    private var showDone: Bool { spec.showDone ?? true }

    var body: some View {
        if let filePath = spec.resolvedPipelineFilePath(obsidian: model.config.obsidian) {
            FilePipelineView(
                model: model,
                store: model.pipelineFiles,
                search: search,
                spec: spec,
                filePath: filePath,
                index: index
            )
        } else {
            remindersBody
        }
    }

    @ViewBuilder
    private var remindersBody: some View {
        let accent = model.accent(index)
        VStack(spacing: 8) {
            InputShell {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(accent)
                    .frame(width: 14)
                CaptureField(model: model, placeholder: spec.placeholder ?? L.s("写一条，回车保存", "Type and press Return"),
                             text: $draft) {
                    if let first = stages.first { reminders.add(draft, list: first.listName) }
                    draft = ""
                }
            }
            SourceGate(state: reminders.state, what: L.s("提醒事项", "Reminders"), pane: .reminders) {
                if reminders.state != .ready {
                    Hint(text: L.s("正在读取提醒事项…", "Loading Reminders…"))
                } else {
                    let query = search.activeQuery
                    let matchedStageCounts = stages.map { stage in
                        reminders.openItems(stage.listName)
                            .filter { query.isEmpty || SearchMatcher.matches(reminder: $0, sectionTitle: stage.title, query: query) }
                            .count
                    }
                    let matchedDoneCount = showDone
                        ? reminders.doneItems(spec, limit: query.isEmpty ? 10 : nil).items
                            .filter { query.isEmpty || SearchMatcher.matches(reminder: $0, sectionTitle: doneTitle, query: query) }
                            .count
                        : 0
                    let totalMatches = matchedStageCounts.reduce(0, +) + matchedDoneCount

                    if !query.isEmpty && totalMatches == 0 {
                        SearchEmptyState(model: model, search: search, accent: accent)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(stages.enumerated()), id: \.offset) { i, stage in
                                    if query.isEmpty || matchedStageCounts[i] > 0 {
                                        DropSection(accent: accent, drop: { reminders.drop(onList: stage.listName, undone: true) }) {
                                            stageRows(i, stage, accent, query: query)
                                        }
                                    }
                                }
                                if showDone && (query.isEmpty || matchedDoneCount > 0) {
                                    DropSection(accent: accent, drop: { reminders.dropDone() }) {
                                        doneRows(accent, query: query)
                                    }
                                }
                            }
                        }
                        .scrollIndicators(.never)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func stageRows(_ i: Int, _ stage: ListSpec, _ accent: Color, query: SearchQuery) -> some View {
        let baseItems = reminders.openItems(stage.listName)
        let items = query.isEmpty
            ? baseItems
            : baseItems.filter { SearchMatcher.matches(reminder: $0, sectionTitle: stage.title, query: query) }
        let last = i + 1 == stages.count
        let next = last ? doneTitle : stages[i + 1].title
        let sectionKey = "rem:\(index):stage:\(stage.listName)"
        let collapsed = query.isEmpty && fold.isCollapsed(sectionKey, in: .pipelineSections)
        SectionHeader(
            title: stage.title,
            count: items.isEmpty ? nil : "\(items.count)",
            color: i == 0 ? Theme.text.opacity(0.75) : accent,
            first: i == 0,
            collapsed: collapsed,
            onToggleCollapse: { fold.toggle(sectionKey, in: .pipelineSections) }
        )
        if !collapsed {
            if items.isEmpty {
                EmptyLine(text: i == 0
                          ? L.s("想到什么，先在上面敲下来", "Type above to add one")
                          : L.s("拖到这里，或点上一段条目前面的圆圈", "Drag items here, or click a circle in the section above"))
            }
            ForEach(items) { item in
                TodoRow(reminders: reminders, item: item, accent: accent, toggle: { reminders.advance(item, in: spec) },
                        hint: last ? L.s("点一下标记「\(next)」", "Click to mark as “\(next)”")
                                   : L.s("点一下移到「\(next)」", "Click to move to “\(next)”")) {
                    ForEach(Array(stages.enumerated()), id: \.offset) { j, s in
                        if j != i {
                            Button(L.s("移到「\(s.title)」", "Move to “\(s.title)”")) { reminders.place(item, list: s.listName, done: false) }
                        }
                    }
                    Button(L.s("标记「\(doneTitle)」", "Mark as “\(doneTitle)”")) { reminders.place(item, list: item.list, done: true) }
                    EntityActionMenu.items(for: item.title, model: model, allowWikiLinks: false)
                    Divider()
                    Button(L.s("删除", "Delete"), role: .destructive) { reminders.delete(item) }
                }
            }
        }
    }

    @ViewBuilder
    private func doneRows(_ accent: Color, query: SearchQuery) -> some View {
        let done = reminders.doneItems(spec, limit: query.isEmpty ? 10 : nil)
        let items = query.isEmpty
            ? done.items
            : done.items.filter { SearchMatcher.matches(reminder: $0, sectionTitle: doneTitle, query: query) }
        let doneKey = "rem:\(index):done"
        let collapsed = query.isEmpty && fold.isCollapsed(doneKey, in: .pipelineSections)
        SectionHeader(
            title: doneTitle,
            count: query.isEmpty ? L.s("本月 \(done.thisMonth)", "\(done.thisMonth) this month") : "\(items.count)",
            color: Theme.faint,
            collapsed: collapsed,
            onToggleCollapse: { fold.toggle(doneKey, in: .pipelineSections) }
        )
        if !collapsed {
            ForEach(items) { item in
                let back = stages.first { $0.listName == item.list }?.title ?? stages.last?.title ?? ""
                TodoRow(reminders: reminders, item: item, accent: accent, toggle: { reminders.advance(item, in: spec) },
                        hint: L.s("点一下退回「\(back)」", "Click to move back to “\(back)”")) {
                    ForEach(Array(stages.enumerated()), id: \.offset) { _, s in
                        Button(L.s("退回「\(s.title)」", "Move back to “\(s.title)”")) { reminders.place(item, list: s.listName, done: false) }
                    }
                    EntityActionMenu.items(for: item.title, model: model, allowWikiLinks: false)
                    Divider()
                    Button(L.s("删除", "Delete"), role: .destructive) { reminders.delete(item) }
                }
            }
        }
    }
}
