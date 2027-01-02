import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// File-backed pipeline view (headings mode or inline tag mode).
struct FilePipelineView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: MarkdownPipelineState
    @ObservedObject var search: SearchState
    @ObservedObject var fold: FoldState
    let spec: TabSpec
    let filePath: String
    let index: Int

    @State private var selectedTag: String?
    @State private var groupBySection = false
    @State private var targetSection: String?

    init(model: AppModel, store: MarkdownPipelineState, search: SearchState, spec: TabSpec, filePath: String, index: Int) {
        self.model = model
        self.store = store
        self.search = search
        self.fold = model.fold
        self.spec = spec
        self.filePath = filePath
        self.index = index
        let saved = model.demo ? nil : UserDefaults.standard.string(forKey: Self.sectionStorageKey(filePath))
        _targetSection = State(initialValue: saved)
    }

    private var stages: [ListSpec] { spec.stages ?? [] }
    private var doneTitle: String { spec.resolvedDoneTitle }
    private var showDone: Bool { spec.showDone ?? true }
    private var isTagMode: Bool { spec.resolvedPipelineMode == .tags }
    private var isChecklistMode: Bool { spec.resolvedPipelineMode == .checklist }
    private var isSinglePool: Bool { !isChecklistMode && stages.count <= 1 && !showDone }
    private var activeMonth: PipelineMonthPeriod? { model.resolvedPipelineMonth(for: spec) }
    private var orderedStageIndices: [Int] {
        PipelineStageStyle.displayOrder(stageCount: stages.count, isTagMode: isTagMode)
    }
    private var fileName: String { (filePath as NSString).lastPathComponent }
    private var missingFileSourceKind: MissingFileSourceKind {
        .pipeline(
            mode: spec.resolvedPipelineMode,
            stages: stages.map(\.title),
            doneTitle: doneTitle,
            showDone: showDone,
            initialContent: spec.resolvedNewFileContent(for: activeMonth, boundary: model.diaryDayBoundary)
        )
    }

    private static func sectionStorageKey(_ filePath: String) -> String {
        "pipeline.targetSection.\(filePath)"
    }

    private var availableSections: [String] {
        store.sectionHeadings(for: filePath)
    }

    private var effectiveTargetSection: String? {
        guard isTagMode else { return nil }
        if let targetSection, availableSections.contains(where: { $0.lowercased() == targetSection.lowercased() }) {
            return targetSection
        }
        return availableSections.first
    }

    var body: some View {
        let accent = model.accent(index)
        let sourceState = store.state(for: filePath)
        let query = search.activeQuery
        let allVisible = store.visibleOpenItems(for: filePath)
        let availableTags = PipelineFilterBar.resolveAvailableTags(spec: spec, items: store.items(for: filePath))
        let filteredOpen = allVisible.filter { item in
            guard PipelineFilterBar.matches(tag: selectedTag, item: item) else { return false }
            guard !query.isEmpty else { return true }
            let title = isChecklistMode
                ? ""
                : (item.stageIndex.flatMap { stages.indices.contains($0) ? stages[$0].title : nil } ?? "")
            return SearchMatcher.matches(pipelineFileItem: item, stageTitle: title, query: query)
        }
        let grouped = model.ideasSortMode == .wikiLinkGroup
            ? model.groupedPipelineItems(
                filteredOpen,
                rawTitle: \.rawTitle,
                pinKey: { "pipe:\($0.filePath)|\($0.stableKey)" },
                timestamp: { Date(timeIntervalSince1970: Double($0.lineIndex)) },
                stableID: \.id
            )
            : []
        let usingSectionGroups = isTagMode && groupBySection && model.ideasSortMode == .smart
        let sectionNames = usingSectionGroups ? orderedSectionNames(from: filteredOpen) : []
        let activeFoldDomain: FoldDomain = model.ideasSortMode == .wikiLinkGroup ? .pipelineGroups : .pipelineSections
        let activeGroupIDs: [String] = {
            if model.ideasSortMode == .wikiLinkGroup {
                return grouped.map(\.key.id)
            }
            if usingSectionGroups {
                var ids = sectionNames.map { "file:\(filePath):section:\($0)" }
                if showDone { ids.append("file:\(filePath):done") }
                return ids
            }
            if model.ideasSortMode == .latest || isSinglePool || isChecklistMode { return [] }
            var ids = orderedStageIndices.map { "file:\(filePath):stage:\($0)" }
            if showDone { ids.append("file:\(filePath):done") }
            return ids
        }()

        let sectionPicker: AnyView? = (isTagMode && !availableSections.isEmpty)
            ? AnyView(PipelineSectionPicker(
                sections: availableSections,
                selected: effectiveTargetSection,
                accent: accent
            ) { chosen in
                targetSection = chosen
                if !model.demo {
                    UserDefaults.standard.set(chosen, forKey: Self.sectionStorageKey(filePath))
                }
            })
            : nil

        VStack(spacing: 8) {
            QuickCaptureBar(
                model: model,
                placeholder: spec.placeholder ?? (isChecklistMode
                    ? L.s("记一条事项…（⌘⏎ 写入 \(fileName)）", "Add an item… (⌘⏎ Save to \(fileName))")
                    : L.s("记一条灵感…（⌘⏎ 写入 \(fileName)）", "Capture an idea… (⌘⏎ Save to \(fileName))")),
                dotColor: accent,
                showPriority: false,
                outlineMode: true,
                primaryPillLabel: isChecklistMode ? L.s("⌘⏎ 记入", "⌘⏎ Add") : L.s("⌘⏎ 记入灵感", "⌘⏎ Save"),
                primaryPillColor: accent,
                primaryMenuLabel: L.s("记入 \(fileName)", "Save to \(fileName)"),
                footerLeadingView: sectionPicker,
                onPrimarySubmit: { rawText, _, showFeedback, restoreDraft in
                    store.appendOutline(
                        rawText,
                        filePath: filePath,
                        spec: spec,
                        stageIndex: 0,
                        targetSection: effectiveTargetSection,
                        month: activeMonth,
                        boundary: model.diaryDayBoundary
                    ) { result in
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

            FilePipelineToolbar(
                model: model,
                store: store,
                fold: fold,
                spec: spec,
                filePath: filePath,
                accent: accent,
                count: filteredOpen.count,
                total: allVisible.count,
                isFiltering: !query.isEmpty || selectedTag != nil,
                foldDomain: activeFoldDomain,
                groupIDs: activeGroupIDs,
                smartTitle: (isSinglePool || isChecklistMode)
                    ? L.s("默认（置顶 / 文件顺序）", "Default (Pinned / File Order)")
                    : L.s("默认（按阶段）", "Default (By Stage)"),
                onOpenFile: {
                    model.openLocalOrObsidianFile(filePath, sourceKind: missingFileSourceKind, displayLabel: fileName)
                },
                onRefresh: {
                    store.refresh(filePath: filePath, spec: spec, month: activeMonth, boundary: model.diaryDayBoundary, force: true)
                }
            )

            PipelineFilterBar(
                availableTags: availableTags,
                selectedTag: $selectedTag,
                showGroupingSwitch: isTagMode && model.ideasSortMode == .smart && !isSinglePool,
                groupBySection: $groupBySection,
                accent: accent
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
            } else if model.ideasSortMode == .latest {
                latestContent(items: filteredOpen, accent: accent, query: query)
            } else if isChecklistMode {
                checklistContent(items: filteredOpen, accent: accent, query: query)
            } else if usingSectionGroups {
                sectionGroupedContent(items: filteredOpen, sectionNames: sectionNames, accent: accent, query: query)
            } else if isSinglePool {
                singlePoolContent(items: filteredOpen, accent: accent, query: query)
            } else {
                multiStageContent(accent: accent, query: query)
            }
        }
        .onAppear {
            store.refresh(filePath: filePath, spec: spec, month: activeMonth, boundary: model.diaryDayBoundary)
        }
        .onChange(of: filePath) { _, nextPath in
            store.refresh(filePath: nextPath, spec: spec, month: activeMonth, boundary: model.diaryDayBoundary)
        }
    }

    private func orderedSectionNames(from items: [MarkdownPipelineItem]) -> [String] {
        let fallback = L.s("未分组", "Ungrouped")
        var present = Set<String>()
        for item in items {
            present.insert(item.sectionTitle ?? fallback)
        }
        var ordered = availableSections.filter { present.contains($0) }
        if present.contains(fallback), !ordered.contains(fallback) {
            ordered.append(fallback)
        }
        for name in present where !ordered.contains(name) {
            ordered.append(name)
        }
        return ordered
    }

    @ViewBuilder
    private func sectionGroupedContent(
        items: [MarkdownPipelineItem],
        sectionNames: [String],
        accent: Color,
        query: SearchQuery
    ) -> some View {
        let fallback = L.s("未分组", "Ungrouped")
        let isFiltering = !query.isEmpty || selectedTag != nil
        let matchedDoneCount = showDone ? filteredDoneItems(limit: isFiltering ? nil : 10, query: query).count : 0
        if sectionNames.isEmpty && matchedDoneCount == 0 {
            if !query.isEmpty {
                SearchEmptyState(model: model, search: search, accent: accent)
            } else {
                EmptyLine(text: L.s("暂无灵感", "No ideas yet"))
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(sectionNames.enumerated()), id: \.element) { idx, name in
                        let groupItems = items.filter { ($0.sectionTitle ?? fallback) == name }
                        let key = "file:\(filePath):section:\(name)"
                        let collapsed = !isFiltering && fold.isCollapsed(key, in: .pipelineSections)
                        CollapsibleGroupHeader(
                            title: name,
                            countText: "\(groupItems.count)",
                            titleColor: idx == 0 ? Theme.text.opacity(0.85) : accent,
                            collapsed: collapsed,
                            topPadding: idx == 0 ? 4 : 8,
                            bottomPadding: 2,
                            onToggle: { fold.toggle(key, in: .pipelineSections) }
                        )
                        if !collapsed {
                            ForEach(groupItems) { item in
                                pipelineRow(item, stageIndex: item.stageIndex, accent: accent, showDoneToggle: true, showStageBadge: true)
                            }
                        }
                    }
                    if showDone && (!isFiltering || matchedDoneCount > 0) {
                        doneRows(accent, query: query)
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    @ViewBuilder
    private func checklistContent(items: [MarkdownPipelineItem], accent: Color, query: SearchQuery) -> some View {
        let isFiltering = !query.isEmpty || selectedTag != nil
        let sorted = items.sorted { lhs, rhs in
            let lp = model.pins.isPinned("pipe:\(lhs.filePath)|\(lhs.stableKey)")
            let rp = model.pins.isPinned("pipe:\(rhs.filePath)|\(rhs.stableKey)")
            if lp != rp { return lp }
            return lhs.lineIndex > rhs.lineIndex
        }
        let matchedDoneCount = showDone ? filteredDoneItems(limit: isFiltering ? nil : 10, query: query).count : 0

        if sorted.isEmpty && matchedDoneCount == 0 {
            if !query.isEmpty {
                SearchEmptyState(model: model, search: search, accent: accent)
            } else {
                EmptyLine(text: L.s("暂无事项，在上方记一条（支持 ⏎ 换行、⇥ 缩进）", "No items yet — add one above (⏎ newline, ⇥ indent)"))
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(sorted) { item in
                        pipelineRow(item, stageIndex: 0, accent: accent, showDoneToggle: true)
                    }
                    if showDone && matchedDoneCount > 0 {
                        doneRows(accent, query: query)
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    @ViewBuilder
    private func singlePoolContent(items: [MarkdownPipelineItem], accent: Color, query: SearchQuery) -> some View {
        let sorted = items.sorted { lhs, rhs in
            let lp = model.pins.isPinned("pipe:\(lhs.filePath)|\(lhs.stableKey)")
            let rp = model.pins.isPinned("pipe:\(rhs.filePath)|\(rhs.stableKey)")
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
    private func latestContent(items: [MarkdownPipelineItem], accent: Color, query: SearchQuery) -> some View {
        let sorted = items.sorted { lhs, rhs in
            if lhs.lineIndex != rhs.lineIndex { return lhs.lineIndex > rhs.lineIndex }
            return lhs.id < rhs.id
        }
        if sorted.isEmpty {
            if !query.isEmpty {
                SearchEmptyState(model: model, search: search, accent: accent)
            } else {
                EmptyLine(text: L.s("暂无灵感", "No ideas yet"))
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(sorted) { item in
                        pipelineRow(item, stageIndex: item.stageIndex ?? 0, accent: accent, showDoneToggle: !isSinglePool, showStageBadge: true)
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
                    WikiLinkGroupedSectionList(
                        groups: grouped,
                        fold: fold,
                        domain: .pipelineGroups,
                        isSearching: !query.isEmpty,
                        allowOpenWikiLink: model.diarySource.isObsidian,
                        onOpenWikiLink: model.diarySource.isObsidian ? { link in
                            model.openObsidianWikiLink(link)
                        } : nil
                    ) { item in
                        pipelineRow(item, stageIndex: item.stageIndex ?? 0, accent: accent, showDoneToggle: !isSinglePool, showStageBadge: true)
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    @ViewBuilder
    private func multiStageContent(accent: Color, query: SearchQuery) -> some View {
        let isFiltering = !query.isEmpty || selectedTag != nil
        let matchedStageCounts = stages.enumerated().map { idx, stage in
            filteredOpenItems(stageIndex: idx, stageTitle: stage.title, query: query).count
        }
        let matchedDoneCount = showDone
            ? filteredDoneItems(limit: isFiltering ? nil : 10, query: query).count
            : 0
        let totalMatches = matchedStageCounts.reduce(0, +) + matchedDoneCount

        if !query.isEmpty && totalMatches == 0 {
            SearchEmptyState(model: model, search: search, accent: accent)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    let visibleIndices = orderedStageIndices.filter { !isFiltering || matchedStageCounts[$0] > 0 }
                    ForEach(Array(visibleIndices.enumerated()), id: \.element) { pos, i in
                        DropSection(accent: accent, drop: { store.drop(onStage: i, filePath: filePath, spec: spec, month: activeMonth, boundary: model.diaryDayBoundary) }) {
                            stageRows(i, stages[i], accent, query: query, isFirst: pos == 0)
                        }
                    }
                    if showDone && (!isFiltering || matchedDoneCount > 0) {
                        DropSection(accent: accent, drop: { store.dropDone(filePath: filePath, spec: spec, month: activeMonth, boundary: model.diaryDayBoundary) }) {
                            doneRows(accent, query: query)
                        }
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    private func filteredOpenItems(stageIndex: Int, stageTitle: String, query: SearchQuery) -> [MarkdownPipelineItem] {
        store.openItems(for: filePath, stageIndex: stageIndex).filter { item in
            PipelineFilterBar.matches(tag: selectedTag, item: item)
                && (query.isEmpty || SearchMatcher.matches(pipelineFileItem: item, stageTitle: stageTitle, query: query))
        }
    }

    private func filteredDoneItems(limit: Int?, query: SearchQuery) -> [MarkdownPipelineItem] {
        store.doneItems(for: filePath, limit: limit).filter { item in
            PipelineFilterBar.matches(tag: selectedTag, item: item)
                && (query.isEmpty || SearchMatcher.matches(pipelineFileItem: item, stageTitle: doneTitle, query: query))
        }
    }

    @ViewBuilder
    private func stageRows(_ i: Int, _ stage: ListSpec, _ accent: Color, query: SearchQuery, isFirst: Bool) -> some View {
        let isFiltering = !query.isEmpty || selectedTag != nil
        let items = filteredOpenItems(stageIndex: i, stageTitle: stage.title, query: query)
        let sectionKey = "file:\(filePath):stage:\(i)"
        let collapsed = !isFiltering && fold.isCollapsed(sectionKey, in: .pipelineSections)
        let titleColor = isTagMode
            ? PipelineStageStyle.color(stageIndex: i, stageCount: stages.count, isDone: false, fallback: accent)
            : (i == 0 ? Theme.text.opacity(0.85) : accent)
        CollapsibleGroupHeader(
            title: stage.title,
            countText: items.isEmpty ? "0" : "\(items.count)",
            titleColor: titleColor,
            collapsed: collapsed,
            topPadding: isFirst ? 4 : 8,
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
        let isFiltering = !query.isEmpty || selectedTag != nil
        let done = filteredDoneItems(limit: isFiltering ? nil : 10, query: query)
        let doneKey = "file:\(filePath):done"
        let collapsed = !isFiltering && fold.isCollapsed(doneKey, in: .pipelineSections)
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
        showDoneToggle: Bool,
        showStageBadge: Bool = false
    ) -> some View {
        let last = stageIndex.map { $0 + 1 == stages.count } ?? false
        let nextTitle = last ? doneTitle : (stageIndex.flatMap { stages.indices.contains($0 + 1) ? stages[$0 + 1].title : nil } ?? doneTitle)
        let hint: String = {
            if isChecklistMode {
                return item.isDone
                    ? L.s("点一下标为未完成", "Click to mark as undone")
                    : L.s("点一下标记已完成", "Click to mark as done")
            }
            return item.isDone
                ? L.s("点一下退回「\(stages.last?.title ?? "")」", "Click to move back to “\(stages.last?.title ?? "")”")
                : (last ? L.s("点一下标记「\(nextTitle)」", "Click to mark as “\(nextTitle)”") : L.s("点一下移到「\(nextTitle)」", "Click to move to “\(nextTitle)”"))
        }()
        let resolvedColor = isTagMode ? PipelineStageStyle.color(stageIndex: stageIndex, stageCount: stages.count, isDone: item.isDone, fallback: accent) : accent
        let badge = (showStageBadge && isTagMode && !item.isDone) ? stageIndex.flatMap { $0 > 0 && stages.indices.contains($0) ? stages[$0].title : nil } : nil
        return FilePipelineRow(
            model: model, store: store, pins: model.pins, fold: fold, item: item,
            accent: accent, spec: spec, showDoneToggle: showDoneToggle,
            toggle: { store.advance(item, spec: spec, month: activeMonth, boundary: model.diaryDayBoundary) }, hint: hint,
            stageBadge: badge, stageColor: resolvedColor,
            onOpenSource: { model.openLocalOrObsidianFile(filePath, sourceKind: missingFileSourceKind, displayLabel: fileName) }
        ) {
            if isChecklistMode {
                Button(item.isDone ? L.s("标为未完成", "Mark as Undone") : L.s("标记「\(doneTitle)」", "Mark as “\(doneTitle)”")) {
                    store.place(item, toStageIndex: item.isDone ? 0 : nil, toDone: !item.isDone, spec: spec, month: activeMonth, boundary: model.diaryDayBoundary)
                }
            } else if !isSinglePool {
                ForEach(Array(stages.enumerated()), id: \.offset) { j, s in
                    if item.isDone || j != stageIndex {
                        Button(item.isDone
                               ? L.s("退回「\(s.title)」", "Move back to “\(s.title)”")
                               : L.s("移到「\(s.title)」", "Move to “\(s.title)”")) {
                            store.place(item, toStageIndex: j, toDone: false, spec: spec, month: activeMonth, boundary: model.diaryDayBoundary)
                        }
                    }
                }
                if !item.isDone && showDone {
                    Button(L.s("标记「\(doneTitle)」", "Mark as “\(doneTitle)”")) {
                        store.place(item, toStageIndex: nil, toDone: true, spec: spec, month: activeMonth, boundary: model.diaryDayBoundary)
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
