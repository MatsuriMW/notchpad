import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// File-backed pipeline view reading/writing `## Stage` headings (or flat bullet lists) in a Markdown file.
struct FilePipelineView: View {
    let model: AppModel
    @ObservedObject var store: MarkdownPipelineState
    @ObservedObject var search: SearchState
    @ObservedObject var fold: FoldState
    let spec: TabSpec
    let filePath: String
    let index: Int

    @State private var draft = ""

    init(model: AppModel, store: MarkdownPipelineState, search: SearchState, spec: TabSpec, filePath: String, index: Int) {
        self.model = model
        self.store = store
        self.search = search
        self.fold = model.fold
        self.spec = spec
        self.filePath = filePath
        self.index = index
    }

    private var stages: [ListSpec] { spec.stages ?? [] }
    private var doneTitle: String { spec.resolvedDoneTitle }
    private var showDone: Bool { spec.showDone ?? true }
    private var fileName: String { (filePath as NSString).lastPathComponent }
    private var missingFileSourceKind: MissingFileSourceKind {
        .pipeline(stages: stages.map(\.title), doneTitle: doneTitle, showDone: showDone)
    }

    var body: some View {
        let accent = model.accent(index)
        VStack(spacing: 8) {
            InputShell {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(accent)
                    .frame(width: 14)
                CaptureField(
                    model: model,
                    placeholder: spec.placeholder ?? L.s("写一条到 \(fileName)，回车保存", "Add to \(fileName) — press Return"),
                    text: $draft
                ) {
                    store.add(draft, filePath: filePath, spec: spec, stageIndex: 0)
                    draft = ""
                }
            }

            fileToolbar(accent: accent)

            if let notice = store.writeNotice {
                InlineNoticeBanner(text: notice)
            }

            let sourceState = store.state(for: filePath)
            if case .failed(let msg) = sourceState {
                Hint(text: msg)
            } else if sourceState != .ready {
                Hint(text: L.s("正在读取 \(fileName)…", "Loading \(fileName)…"))
            } else {
                let query = search.activeQuery
                let matchedStageCounts = stages.enumerated().map { idx, stage in
                    store.openItems(for: filePath, stageIndex: idx)
                        .filter { query.isEmpty || SearchMatcher.matches(pipelineFileItem: $0, stageTitle: stage.title, query: query) }
                        .count
                }
                let matchedDoneCount = showDone
                    ? store.doneItems(for: filePath, limit: query.isEmpty ? 10 : nil)
                        .filter { query.isEmpty || SearchMatcher.matches(pipelineFileItem: $0, stageTitle: doneTitle, query: query) }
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
                                    DropSection(accent: accent, drop: { store.drop(onStage: i, filePath: filePath, spec: spec) }) {
                                        stageRows(i, stage, accent, query: query)
                                    }
                                }
                            }
                            if showDone && (query.isEmpty || matchedDoneCount > 0) {
                                DropSection(accent: accent, drop: { store.dropDone(filePath: filePath, spec: spec) }) {
                                    doneRows(accent, query: query)
                                }
                            }
                        }
                    }
                    .scrollIndicators(.never)
                }
            }
        }
        .onAppear {
            store.refresh(filePath: filePath, spec: spec)
        }
    }

    private func fileToolbar(accent: Color) -> some View {
        HStack(spacing: 6) {
            Button { model.openLocalOrObsidianFile(filePath, sourceKind: missingFileSourceKind, displayLabel: fileName) } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(fileName)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(accent.opacity(0.9))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(accent.opacity(0.12)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(filePath)

            Spacer()

            Button {
                model.endEdit(save: true)
                model.showingSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.dim)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L.s("在设置中更换或解绑文件", "Change or unbind file in Settings"))

            Button { store.refresh(filePath: filePath, spec: spec, force: true) } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.dim)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L.s("刷新文件", "Refresh file"))
        }
        .padding(.horizontal, 6)
    }

    @ViewBuilder
    private func stageRows(_ i: Int, _ stage: ListSpec, _ accent: Color, query: SearchQuery) -> some View {
        let baseItems = store.openItems(for: filePath, stageIndex: i)
        let items = query.isEmpty
            ? baseItems
            : baseItems.filter { SearchMatcher.matches(pipelineFileItem: $0, stageTitle: stage.title, query: query) }
        let last = i + 1 == stages.count
        let next = last ? doneTitle : stages[i + 1].title
        let sectionKey = "file:\(filePath):stage:\(i)"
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
                FilePipelineRow(
                    model: model,
                    store: store,
                    fold: fold,
                    item: item,
                    accent: accent,
                    spec: spec,
                    toggle: { store.advance(item, spec: spec) },
                    hint: last
                        ? L.s("点一下标记「\(next)」", "Click to mark as “\(next)”")
                        : L.s("点一下移到「\(next)」", "Click to move to “\(next)”")
                ) {
                    ForEach(Array(stages.enumerated()), id: \.offset) { j, s in
                        if j != i {
                            Button(L.s("移到「\(s.title)」", "Move to “\(s.title)”")) {
                                store.place(item, toStageIndex: j, toDone: false, spec: spec)
                            }
                        }
                    }
                    Button(L.s("标记「\(doneTitle)」", "Mark as “\(doneTitle)”")) {
                        store.place(item, toStageIndex: nil, toDone: true, spec: spec)
                    }
                    Button(L.s("打开绑定文件", "Open bound file")) {
                        model.openLocalOrObsidianFile(filePath, sourceKind: missingFileSourceKind, displayLabel: fileName)
                    }
                    EntityActionMenu.items(
                        for: item.rawTitle,
                        model: model,
                        contextFilePath: filePath,
                        allowWikiLinks: model.diarySource.isObsidian,
                        onOpenWikiLink: { link in
                            model.obsidian.openWikiLink(link, source: model.diarySource, demo: model.demo, collapse: model.collapse)
                        }
                    )
                    Divider()
                    Button(L.s("删除", "Delete"), role: .destructive) {
                        store.delete(item, spec: spec)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func doneRows(_ accent: Color, query: SearchQuery) -> some View {
        let baseDone = store.doneItems(for: filePath, limit: query.isEmpty ? 10 : nil)
        let done = query.isEmpty
            ? baseDone
            : baseDone.filter { SearchMatcher.matches(pipelineFileItem: $0, stageTitle: doneTitle, query: query) }
        let doneKey = "file:\(filePath):done"
        let collapsed = query.isEmpty && fold.isCollapsed(doneKey, in: .pipelineSections)
        SectionHeader(
            title: doneTitle,
            count: done.isEmpty ? nil : "\(done.count)",
            color: Theme.faint,
            collapsed: collapsed,
            onToggleCollapse: { fold.toggle(doneKey, in: .pipelineSections) }
        )
        if !collapsed {
            ForEach(done) { item in
                let back = stages.last?.title ?? ""
                FilePipelineRow(
                    model: model,
                    store: store,
                    fold: fold,
                    item: item,
                    accent: accent,
                    spec: spec,
                    toggle: { store.advance(item, spec: spec) },
                    hint: L.s("点一下退回「\(back)」", "Click to move back to “\(back)”")
                ) {
                    ForEach(Array(stages.enumerated()), id: \.offset) { j, s in
                        Button(L.s("退回「\(s.title)」", "Move back to “\(s.title)”")) {
                            store.place(item, toStageIndex: j, toDone: false, spec: spec)
                        }
                    }
                    Button(L.s("打开绑定文件", "Open bound file")) {
                        model.openLocalOrObsidianFile(filePath, sourceKind: missingFileSourceKind, displayLabel: fileName)
                    }
                    EntityActionMenu.items(
                        for: item.rawTitle,
                        model: model,
                        contextFilePath: filePath,
                        allowWikiLinks: model.diarySource.isObsidian,
                        onOpenWikiLink: { link in
                            model.obsidian.openWikiLink(link, source: model.diarySource, demo: model.demo, collapse: model.collapse)
                        }
                    )
                    Divider()
                    Button(L.s("删除", "Delete"), role: .destructive) {
                        store.delete(item, spec: spec)
                    }
                }
            }
        }
    }
}

private struct FilePipelineRow<M: View>: View {
    let model: AppModel
    @ObservedObject var store: MarkdownPipelineState
    @ObservedObject var fold: FoldState
    let item: MarkdownPipelineItem
    let accent: Color
    let spec: TabSpec
    let toggle: () -> Void
    var hint: String?
    @ViewBuilder let menu: () -> M

    @State private var hover = false

    var body: some View {
        let isEditing = store.editingItemID == item.id
        let expandedKey = "pipe:\(item.id)"
        let childrenExpanded = !item.childLines.isEmpty && fold.isChildrenExpanded(expandedKey)

        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 8) {
                Button(action: toggle) {
                    ZStack {
                        if item.isDone {
                            Circle()
                                .fill(Theme.taskDone.opacity(0.14))
                                .overlay(Circle().strokeBorder(Theme.taskDone.opacity(0.75), lineWidth: 1.3))
                            Image(systemName: "checkmark")
                                .font(.system(size: 7, weight: .black))
                                .foregroundStyle(Theme.taskDone)
                        } else {
                            Circle().strokeBorder(accent, lineWidth: 1.3)
                        }
                    }
                    .frame(width: 14, height: 14)
                    .frame(width: 20, height: 18)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(hint ?? "")

                if isEditing {
                    EditField(
                        text: $store.editDraft,
                        onCancel: { store.endEdit(save: false, spec: spec) },
                        onSave: { store.endEdit(save: true, spec: spec) }
                    )
                    .padding(.top, 1)
                } else {
                    HStack(spacing: 6) {
                        RichEntityText(
                            text: item.rawTitle,
                            fontSize: 13,
                            color: item.isDone ? Theme.dim : Theme.text,
                            strikethrough: item.isDone,
                            strikethroughColor: Theme.dim,
                            lineLimit: 2
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(TitleHitArea(
                            text: item.title,
                            onClick: { store.beginEdit(item, spec: spec) },
                            onDragStart: { store.titleDragActive = true; store.beginDrag(item) },
                            onDragEnd: { store.clearDrag() }
                        ))
                        if item.childLineCount > 0 {
                            ChildLinesDisclosureBadge(
                                count: item.childLineCount,
                                expanded: childrenExpanded
                            ) {
                                fold.toggleChildren(expandedKey)
                            }
                        }
                    }
                    .padding(.top, 1)
                }
            }

            if childrenExpanded {
                OutlineTreeView(
                    taskKey: expandedKey,
                    rawChildLines: item.childLines,
                    fold: fold,
                    model: model,
                    contextFilePath: item.filePath,
                    allowWikiLinks: true,
                    leadingPadding: 28,
                    onOpenWikiLink: { link in
                        model.obsidian.openWikiLink(link, source: model.diarySource, demo: model.demo, collapse: model.collapse)
                    }
                )
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(isEditing ? Theme.field : (hover ? Theme.hover : .clear)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu { menu() }
    }
}
