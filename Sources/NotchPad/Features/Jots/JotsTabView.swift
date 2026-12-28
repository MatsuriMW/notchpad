import SwiftUI

// MARK: - 速记（备忘录，保留向后兼容）

struct JotsView: View {
    let model: AppModel
    @ObservedObject var notes: NotesState
    @ObservedObject var search: SearchState
    let spec: TabSpec
    let index: Int

    @State private var draft = ""
    @State private var stamp: Date?

    var body: some View {
        let accent = model.accent(index)
        let folder = spec.folderName
        let allJots = notes.jots[folder] ?? []
        let query = search.activeQuery
        let jots = query.isEmpty ? allJots : allJots.filter { SearchMatcher.matches(jot: $0, query: query) }
        VStack(spacing: 8) {
            InputShell(alignment: .firstTextBaseline) {
                Group {
                    if let stamp {
                        Text(Fmt.time.string(from: stamp))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    } else {
                        Image(systemName: "plus").font(.system(size: 11, weight: .bold))
                    }
                }
                .foregroundStyle(accent)
                .frame(width: 40, alignment: .leading)
                CaptureField(model: model,
                             placeholder: spec.placeholder ?? L.s("想到什么，写下来，或点右边的话筒说出来",
                                                                  "Jot it down, or click the mic to dictate"),
                             text: $draft, multiline: true, focusTick: notes.focusTick,
                             onFocusChange: { focused in
                                 if focused, draft.isEmpty { stamp = Date() }
                                 if !focused, draft.isEmpty { stamp = nil }
                             }) {
                    notes.add(draft, folder: folder)
                    draft = ""
                    stamp = Date()
                }
                Button { notes.dictate(makeKey: model.makeKey) } label: {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(accent)
                        .frame(width: 22, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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
                    list(jots, folder: folder, accent: accent)
                }
            }
        }
    }

    private func list(_ jots: [Jot], folder: String, accent: Color) -> some View {
        let cal = Calendar.current
        let groups = Dictionary(grouping: jots) { cal.startOfDay(for: $0.date) }
            .sorted { $0.key > $1.key }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(groups, id: \.key) { day, items in
                    Text(Fmt.dayLabel(day))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.faint)
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        .padding(.bottom, 2)
                    ForEach(items) { jot in
                        JotRow(model: model, jot: jot, accent: accent, open: { notes.open(jot, collapse: model.collapse) },
                               delete: { notes.delete(jot, folder: folder) })
                    }
                }
            }
        }
        .scrollIndicators(.never)
    }
}

struct JotRow: View {
    let model: AppModel
    let jot: Jot
    let accent: Color
    let open: () -> Void
    let delete: () -> Void

    @State private var hover = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(Fmt.time.string(from: jot.date))
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(accent.opacity(0.75))
                .frame(width: 40, alignment: .leading)
            RichEntityText(
                text: jot.headline,
                fontSize: 13,
                color: Theme.text,
                lineLimit: 1
            )
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hover ? Theme.hover : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .help(jot.text)
        .onTapGesture(perform: open)
        .contextMenu {
            Button(L.s("在备忘录中打开", "Open in Notes"), action: open)
            EntityActionMenu.items(
                for: jot.text,
                model: model,
                allowWikiLinks: false,
                leadingDivider: true,
                trailingDivider: true
            )
            Button(L.s("删除（移到最近删除）", "Delete (moves to Recently Deleted)"), role: .destructive, action: delete)
        }
    }
}
