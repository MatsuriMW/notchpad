import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// File-backed pipeline view reading/writing `## Stage` headings (or flat bullet lists) in a Markdown file.
struct FilePipelineView: View {
    let model: AppModel
    @ObservedObject var store: MarkdownPipelineState
    let spec: TabSpec
    let filePath: String
    let index: Int

    @State private var draft = ""

    private var stages: [ListSpec] { spec.stages ?? [] }
    private var doneTitle: String { spec.resolvedDoneTitle }
    private var showDone: Bool { spec.showDone ?? true }
    private var fileName: String { (filePath as NSString).lastPathComponent }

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
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(stages.enumerated()), id: \.offset) { i, stage in
                            DropSection(accent: accent, drop: { store.drop(onStage: i, filePath: filePath, spec: spec) }) {
                                stageRows(i, stage, accent)
                            }
                        }
                        if showDone {
                            DropSection(accent: accent, drop: { store.dropDone(filePath: filePath, spec: spec) }) {
                                doneRows(accent)
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .onAppear {
            store.refresh(filePath: filePath, spec: spec)
        }
    }

    private func fileToolbar(accent: Color) -> some View {
        HStack(spacing: 6) {
            Button { model.openLocalOrObsidianFile(filePath) } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(fileName)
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
    private func stageRows(_ i: Int, _ stage: ListSpec, _ accent: Color) -> some View {
        let items = store.openItems(for: filePath, stageIndex: i)
        let last = i + 1 == stages.count
        let next = last ? doneTitle : stages[i + 1].title
        SectionHeader(
            title: stage.title,
            count: items.isEmpty ? nil : "\(items.count)",
            color: i == 0 ? Theme.text.opacity(0.75) : accent,
            first: i == 0
        )
        if items.isEmpty {
            EmptyLine(text: i == 0
                      ? L.s("想到什么，先在上面敲下来", "Type above to add one")
                      : L.s("拖到这里，或点上一段条目前面的圆圈", "Drag items here, or click a circle in the section above"))
        }
        ForEach(items) { item in
            FilePipelineRow(
                store: store,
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
                    model.openLocalOrObsidianFile(filePath)
                }
                Divider()
                Button(L.s("删除", "Delete"), role: .destructive) {
                    store.delete(item, spec: spec)
                }
            }
        }
    }

    @ViewBuilder
    private func doneRows(_ accent: Color) -> some View {
        let done = store.doneItems(for: filePath)
        SectionHeader(title: doneTitle, count: done.isEmpty ? nil : "\(done.count)", color: Theme.faint)
        ForEach(done) { item in
            let back = stages.last?.title ?? ""
            FilePipelineRow(
                store: store,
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
                    model.openLocalOrObsidianFile(filePath)
                }
                Divider()
                Button(L.s("删除", "Delete"), role: .destructive) {
                    store.delete(item, spec: spec)
                }
            }
        }
    }
}

private struct FilePipelineRow<M: View>: View {
    @ObservedObject var store: MarkdownPipelineState
    let item: MarkdownPipelineItem
    let accent: Color
    let spec: TabSpec
    let toggle: () -> Void
    var hint: String?
    @ViewBuilder let menu: () -> M

    @State private var hover = false
    @FocusState private var editFocused: Bool

    var body: some View {
        let isEditing = store.editingItemID == item.id

        HStack(alignment: .top, spacing: 8) {
            Button(action: toggle) {
                ZStack {
                    Circle().strokeBorder(item.isDone ? Theme.faint : accent, lineWidth: 1.3)
                    if item.isDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 7, weight: .black))
                            .foregroundStyle(Theme.dim)
                    }
                }
                .frame(width: 14, height: 14)
                .frame(width: 20, height: 18)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(hint ?? "")

            if isEditing {
                VStack(alignment: .trailing, spacing: 5) {
                    TextField("", text: $store.editDraft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1...4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.black.opacity(0.45))
                                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(Theme.hairline, lineWidth: 1))
                        )
                        .focused($editFocused)
                        .onSubmit { store.endEdit(save: true, spec: spec) }
                        .onAppear { DispatchQueue.main.async { editFocused = true } }

                    HStack(spacing: 6) {
                        Button(L.s("取消", "Cancel")) { store.endEdit(save: false, spec: spec) }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.dim)
                        Button(L.s("保存", "Save")) { store.endEdit(save: true, spec: spec) }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.text.opacity(0.9)))
                    }
                }
                .padding(.top, 1)
            } else {
                HStack(spacing: 6) {
                    WikiLinkText(
                        text: item.rawTitle,
                        font: .system(size: 13),
                        color: item.isDone ? Theme.dim : Theme.text,
                        strikethrough: item.isDone,
                        strikethroughColor: Theme.dim,
                        lineLimit: 2
                    )
                    if item.childLineCount > 0 {
                        Text("+\(item.childLineCount)")
                            .font(.system(size: 9.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Theme.faint)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 1)
                .overlay(TitleHitArea(
                    text: item.title,
                    onClick: { store.beginEdit(item) },
                    onDragStart: { store.titleDragActive = true; store.beginDrag(item) },
                    onDragEnd: { store.clearDrag() }
                ))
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
