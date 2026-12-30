import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Toolbar for file-backed pipelines, with an optional compact month switcher for monthly templates.
struct FilePipelineToolbar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: MarkdownPipelineState
    let fold: FoldState
    let spec: TabSpec
    let filePath: String
    let accent: Color
    let count: Int
    let total: Int
    let isFiltering: Bool
    let foldDomain: FoldDomain
    let groupIDs: [String]
    let smartTitle: String
    let onOpenFile: () -> Void
    let onRefresh: () -> Void

    private var fileName: String { (filePath as NSString).lastPathComponent }
    private var isTagMode: Bool { spec.resolvedPipelineMode == .tags }
    private var isChecklistMode: Bool { spec.resolvedPipelineMode == .checklist }

    var body: some View {
        HStack(spacing: 7) {
            ListSummaryLabel(
                text: isFiltering
                    ? L.s("命中 \(count) / 共 \(total)", "\(count) / \(total) matched")
                    : (isChecklistMode ? L.s("待办 \(count) 条", "\(count) open") : L.s("共 \(count) 条", "\(count) ideas")),
                color: isFiltering ? Theme.dim : Theme.faint
            )

            if spec.isMonthlyTemplate {
                PipelineMonthSwitcher(
                    model: model,
                    store: store,
                    spec: spec,
                    filePath: filePath,
                    accent: accent,
                    onOpenFile: onOpenFile
                )
            } else {
                Button(action: onOpenFile) {
                    HStack(spacing: 4) {
                        Image(systemName: isTagMode ? "tag" : (isChecklistMode ? "checklist" : "doc.text"))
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
            }

            Spacer(minLength: 4)

            SortModeMenu(
                mode: $model.ideasSortMode,
                modes: TodoSortMode.allCases,
                smartTitle: smartTitle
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

            ToolbarIconButton(systemName: "slider.horizontal.3", helpText: L.s("在设置中更换或解绑文件", "Change or unbind file in Settings")) {
                model.endEdit(save: true)
                model.showingSettings = true
            }

            ToolbarIconButton(systemName: "arrow.clockwise", helpText: L.s("刷新文件", "Refresh file"), action: onRefresh)
        }
        .padding(.horizontal, 6)
    }
}

private struct PipelineMonthSwitcher: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: MarkdownPipelineState
    let spec: TabSpec
    let filePath: String
    let accent: Color
    let onOpenFile: () -> Void

    var body: some View {
        let boundary = model.diaryDayBoundary
        let month = store.resolvedMonth(for: spec, boundary: boundary)
        let isCurrent = store.isViewingCurrentMonth(for: spec, boundary: boundary)

        HStack(spacing: 4) {
            HStack(spacing: 2) {
                stepButton(symbol: "chevron.left", help: L.s("上个月", "Previous month")) {
                    shift(by: -1)
                }

                Button(action: onOpenFile) {
                    Text(month.displayLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(accent.opacity(0.95))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(filePath)

                stepButton(symbol: "chevron.right", help: L.s("下个月", "Next month")) {
                    shift(by: 1)
                }
            }
            .padding(.horizontal, 3)
            .padding(.vertical, 1)
            .background(Capsule().fill(accent.opacity(0.12)))
            .fixedSize()

            if !isCurrent {
                Button {
                    model.endEdit(save: true)
                    store.resetMonthToCurrent(for: spec)
                    model.refreshPipelineFile(for: spec, force: true)
                    model.syncPipelineWatchers()
                } label: {
                    Text(L.s("本月", "Now"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(accent.opacity(0.16)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help(L.s("返回本月", "Jump to current month"))
            }
        }
    }

    private func stepButton(symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(accent.opacity(0.85))
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func shift(by delta: Int) {
        model.endEdit(save: true)
        _ = store.shiftMonth(for: spec, delta: delta, boundary: model.diaryDayBoundary)
        model.refreshPipelineFile(for: spec, force: true)
        model.syncPipelineWatchers()
    }
}
