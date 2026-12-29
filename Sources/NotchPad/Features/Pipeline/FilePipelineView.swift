import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// File-backed pipeline view (Obsidian-first Ideas inbox or multi-stage Markdown file).
struct FilePipelineView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: MarkdownPipelineState
    @ObservedObject var search: SearchState
    @ObservedObject var fold: FoldState
    let spec: TabSpec
    let filePath: String
    let index: Int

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
    private var isSinglePool: Bool { stages.count <= 1 && !showDone }
    private var fileName: String { (filePath as NSString).lastPathComponent }
    private var missingFileSourceKind: MissingFileSourceKind {
        .pipeline(stages: stages.map(\.title), doneTitle: doneTitle, showDone: showDone)
    }

    var body: some View {
        let accent = model.accent(index)
        let sourceState = store.state(for: filePath)
        let query = search.activeQuery
        let allOpen = stages.indices.flatMap { store.openItems(for: filePath, stageIndex: $0) }
        let filteredOpen = query.isEmpty ? allOpen : allOpen.filter { item in
            let title = item.stageIndex.flatMap { stages.indices.contains($0) ? stages[$0].title : nil } ?? ""
            return SearchMatcher.matches(pipelineFileItem: item, stageTitle: title, query: query)
        }
        let grouped = model.ideasSortMode == .wikiLinkGroup
            ? model.groupedPipelineItems(
                filteredOpen,
                rawTitle: \.rawTitle,
                pinKey: { "pipe:\($0.filePath)|\($0.title)" },
                timestamp: { Date(timeIntervalSince1970: Double($0.lineIndex)) },
                stableID: \.id
            )
            : []
        let activeFoldDomain: FoldDomain = model.ideasSortMode == .wikiLinkGroup ? .pipelineGroups : .pipelineSections
        let activeGroupIDs: [String] = {
            if model.ideasSortMode == .wikiLinkGroup {
                return grouped.map(\.key.id)
            }
            if isSinglePool { return [] }
            var ids = stages.indices.map { "file:\(filePath):stage:\($0)" }
            if showDone { ids.append("file:\(filePath):done") }
            return ids
        }()

        VStack(spacing: 8) {
            QuickCaptureBar(
                model: model,
                placeholder: spec.placeholder ?? L.s("记一条灵感…（⌘⏎ 写入 \(fileName)）", "Capture an idea… (⌘⏎ Save to \(fileName))"),
                dotColor: accent,
                showPriority: false,
                outlineMode: true,
                primaryPillLabel: L.s("⌘⏎ 记入灵感", "⌘⏎ Save"),
                primaryPillColor: accent,
                primaryMenuLabel: L.s("记入 \(fileName)", "Save to \(fileName)"),
                onPrimarySubmit: { rawText, _, showFeedback, restoreDraft in
                    store.appendOutline(rawText, filePath: filePath, spec: spec, stageIndex: 0) { result in
                        switch result {
                        case .success(let count):
                            let msg = count > 1
                                ? L.s("已记入 \(fileName)（\(count) 条）", "Saved to \(fileName) (\(count))")
                                : L.s("已记入 \(fileName)", "Saved to \(fileName)")
                            showFeedback(msg, accent)
                            model.onQuickCaptureSubmitted?(msg, false)
                        case .failure(let err):
                            restoreDraft()
                            showFeedback(err.localizedMessage, Theme.pink)
                            model.onQuickCaptureSubmitted?(err.localizedMessage, true)
                        }
                    }
                }
            )

            fileToolbar(
                accent: accent,
                count: filteredOpen.count,
                total: allOpen.count,
                isSearching: !query.isEmpty,
                foldDomain: activeFoldDomain,
                groupIDs: activeGroupIDs
            )

            if let notice = store.writeNotice {
                InlineNoticeBanner(text: notice)
            }

            if case .failed(let msg) = sourceState {
                Hint(text: msg)
            } else if sourceState != .ready {
                Hint(text: L.s("正在读取 \(fileName)…", "Loading \(fileName)…"))
            } else if model.ideasSortMode == .wikiLinkGroup {
                groupedContent(grouped: grouped, accent: accent, query: query)
            } else if isSinglePool {
                singlePoolContent(items: filteredOpen, accent: accent, query: query)
            } else {
                multiStageContent(accent: accent, query: query)
            }
        }
        .onAppear {
            store.refresh(filePath: filePath, spec: spec)
        }
    }

    private func fileToolbar(
        accent: Color,
        count: Int,
        total: Int,
        isSearching: Bool,
        foldDomain: FoldDomain,
        groupIDs: [String]
    ) -> some View {
        HStack(spacing: 7) {
            Text(isSearching
                 ? L.s("命中 \(count) / 共 \(total)", "\(count) / \(total) matched")
                 : L.s("共 \(count) 条", "\(count) ideas"))
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(isSearching ? Theme.dim : Theme.faint)

            Button { model.openLocalOrObsidianFile(filePath, sourceKind: missingFileSourceKind, displayLabel: fileName) } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 9, weight: .semibold))
                    Text(fileName)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .foregroundStyle(accent.opacity(0.9))
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2)
                .background(Capsule().fill(accent.opacity(0.12)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(filePath)

            Spacer(minLength: 4)

            SortModeMenu(
                mode: $model.ideasSortMode,
                modes: [.smart, .wikiLinkGroup],
                smartTitle: isSinglePool
                    ? L.s("默认（置顶 / 文件顺序）", "Default (Pinned / File Order)")
                    : L.s("默认（按阶段）", "Default (By Stage)")
            )

            if groupIDs.count > 1 {
                let allCollapsed = fold.areAllCollapsed(groupIDs, in: foldDomain)
                FoldAllToggleButton(allCollapsed: allCollapsed) {
                    if allCollapsed {
                        fold.expandAll(in: foldDomain, ids: groupIDs)
                    } else {
                        fold.collapseAll(groupIDs, in: foldDomain)
                    }
                }
            }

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
    private func singlePoolContent(items: [MarkdownPipelineItem], accent: Color, query: SearchQuery) -> some View {
        let sorted = items.sorted { lhs, rhs in
            let lp = model.pins.isPinned("pipe:\(lhs.filePath)|\(lhs.title)")
            let rp = model.pins.isPinned("pipe:\(rhs.filePath)|\(rhs.title)")
            if lp != rp { return lp }
            return lhs.lineIndex > rhs.lineIndex
        }
        if sorted.isEmpty {
            if !query.isEmpty {
                SearchEmptyState(model: model, search: search, accent: accent)
            } else {
                EmptyLine(text: L.s("想到什么，先在上面敲下来（支持 ⏎ 换行、⇥ 缩进）", "Capture an idea above (⏎ newline, ⇥ indent)"))
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(sorted) { item in
                        pipelineRow(item, stageIndex: 0, accent: accent, showDoneToggle: false)
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    @ViewBuilder
    private func groupedContent(
        grouped: [(key: TodoWikiLinkGroupKey, items: [MarkdownPipelineItem])],
        accent: Color,
        query: SearchQuery
    ) -> some View {
        if grouped.isEmpty {
            if !query.isEmpty {
                SearchEmptyState(model: model, search: search, accent: accent)
            } else {
                EmptyLine(text: L.s("暂无灵感", "No ideas yet"))
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(grouped, id: \.key.id) { group in
                        let collapsed = query.isEmpty && fold.isCollapsed(group.key.id, in: .pipelineGroups)
                        let title = group.key.isUngrouped ? L.s("未分组", "Other") : group.key.title
                        let titleColor = group.key.isUngrouped ? Theme.dim : Theme.violet
                        let hasObsidian = model.diarySource.isObsidian
                        CollapsibleGroupHeader(
                            title: title,
                            countText: "\(group.items.count)",
                            titleColor: titleColor,
                            collapsed: collapsed,
                            helpText: (group.key.isUngrouped || !hasObsidian)
                                ? L.s("左键折叠", "Click to collapse")
                                : L.s("左键折叠 · 右键打开「\(group.key.title)」", "Click to collapse · Right-click to open “\(group.key.title)”"),
                            onRightClick: (group.key.isUngrouped || !hasObsidian) ? nil : {
                                model.openObsidianWikiLink(WikiLink(target: group.key.title, raw: "[[\(group.key.title)]]"))
                            },
                            onToggle: { fold.toggle(group.key.id, in: .pipelineGroups) }
                        )
                        if !collapsed {
                            ForEach(group.items) { item in
                                pipelineRow(item, stageIndex: item.stageIndex ?? 0, accent: accent, showDoneToggle: !isSinglePool)
                                    .padding(.leading, 8)
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    @ViewBuilder
    private func multiStageContent(accent: Color, query: SearchQuery) -> some View {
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
                LazyVStack(alignment: .leading, spacing: 2) {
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

    @ViewBuilder
    private func stageRows(_ i: Int, _ stage: ListSpec, _ accent: Color, query: SearchQuery) -> some View {
        let baseItems = store.openItems(for: filePath, stageIndex: i)
        let items = query.isEmpty
            ? baseItems
            : baseItems.filter { SearchMatcher.matches(pipelineFileItem: $0, stageTitle: stage.title, query: query) }
        let sectionKey = "file:\(filePath):stage:\(i)"
        let collapsed = query.isEmpty && fold.isCollapsed(sectionKey, in: .pipelineSections)
        CollapsibleGroupHeader(
            title: stage.title,
            countText: items.isEmpty ? "0" : "\(items.count)",
            titleColor: i == 0 ? Theme.text.opacity(0.85) : accent,
            collapsed: collapsed,
            topPadding: i == 0 ? 4 : 8,
            bottomPadding: 2,
            onToggle: { fold.toggle(sectionKey, in: .pipelineSections) }
        )
        if !collapsed {
            if items.isEmpty {
                EmptyLine(text: i == 0
                          ? L.s("想到什么，先在上面敲下来", "Type above to add one")
                          : L.s("拖到这里，或点上一段条目前面的圆圈", "Drag items here, or click a circle in the section above"))
            }
            ForEach(items) { item in
                pipelineRow(item, stageIndex: i, accent: accent, showDoneToggle: true)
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
        CollapsibleGroupHeader(
            title: doneTitle,
            countText: done.isEmpty ? "0" : "\(done.count)",
            titleColor: Theme.dim,
            collapsed: collapsed,
            topPadding: 8,
            bottomPadding: 2,
            onToggle: { fold.toggle(doneKey, in: .pipelineSections) }
        )
        if !collapsed {
            ForEach(done) { item in
                pipelineRow(item, stageIndex: nil, accent: accent, showDoneToggle: true)
            }
        }
    }

    private func pipelineRow(
        _ item: MarkdownPipelineItem,
        stageIndex: Int?,
        accent: Color,
        showDoneToggle: Bool
    ) -> some View {
        let last = stageIndex.map { $0 + 1 == stages.count } ?? false
        let hint: String = {
            if item.isDone {
                let back = stages.last?.title ?? ""
                return L.s("点一下退回「\(back)」", "Click to move back to “\(back)”")
            }
            let next = last ? doneTitle : (stageIndex.flatMap { stages.indices.contains($0 + 1) ? stages[$0 + 1].title : nil } ?? doneTitle)
            return last
                ? L.s("点一下标记「\(next)」", "Click to mark as “\(next)”")
                : L.s("点一下移到「\(next)」", "Click to move to “\(next)”")
        }()

        return FilePipelineRow(
            model: model,
            store: store,
            pins: model.pins,
            fold: fold,
            item: item,
            accent: accent,
            spec: spec,
            showDoneToggle: showDoneToggle,
            toggle: { store.advance(item, spec: spec) },
            hint: hint,
            onOpenSource: {
                model.openLocalOrObsidianFile(filePath, sourceKind: missingFileSourceKind, displayLabel: fileName)
            }
        ) {
            if !isSinglePool {
                ForEach(Array(stages.enumerated()), id: \.offset) { j, s in
                    if item.isDone || j != stageIndex {
                        Button(item.isDone
                               ? L.s("退回「\(s.title)」", "Move back to “\(s.title)”")
                               : L.s("移到「\(s.title)」", "Move to “\(s.title)”")) {
                            store.place(item, toStageIndex: j, toDone: false, spec: spec)
                        }
                    }
                }
                if !item.isDone && showDone {
                    Button(L.s("标记「\(doneTitle)」", "Mark as “\(doneTitle)”")) {
                        store.place(item, toStageIndex: nil, toDone: true, spec: spec)
                    }
                }
            }
            Button(L.s("打开绑定文件", "Open bound file")) {
                model.openLocalOrObsidianFile(filePath, sourceKind: missingFileSourceKind, displayLabel: fileName)
            }
            EntityActionMenu.items(
                for: item.fullOutlineText,
                model: model,
                contextFilePath: filePath,
                allowWikiLinks: model.diarySource.isObsidian,
                onOpenWikiLink: model.diarySource.isObsidian ? { link in model.openObsidianWikiLink(link) } : nil
            )
        }
    }
}
