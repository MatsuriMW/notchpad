import SwiftUI
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Filter pill bar and grouping switcher for file-backed pipelines.
struct PipelineFilterBar: View {
    let availableTags: [String]
    @Binding var selectedTag: String?
    let showGroupingSwitch: Bool
    @Binding var groupBySection: Bool
    let accent: Color

    var body: some View {
        if !availableTags.isEmpty || showGroupingSwitch {
            HStack(spacing: 6) {
                if !availableTags.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) {
                            SelectablePill(
                                title: L.s("全部", "All"),
                                selected: selectedTag == nil,
                                accent: accent,
                                fontSize: 9.5,
                                horizontalPadding: 7,
                                verticalPadding: 2
                            ) {
                                selectedTag = nil
                            }

                            ForEach(availableTags, id: \.self) { tag in
                                let isSelected = selectedTag?.lowercased() == tag.lowercased()
                                SelectablePill(
                                    title: tag,
                                    selected: isSelected,
                                    accent: accent,
                                    fontSize: 9.5,
                                    horizontalPadding: 7,
                                    verticalPadding: 2
                                ) {
                                    selectedTag = isSelected ? nil : tag
                                }
                            }
                        }
                    }
                    .scrollIndicators(.never)
                }

                Spacer(minLength: 4)

                if showGroupingSwitch {
                    HStack(spacing: 2) {
                        SelectablePill(
                            title: L.s("按阶段", "By Stage"),
                            selected: !groupBySection,
                            accent: accent,
                            unselectedFill: .clear,
                            fontSize: 9.5,
                            horizontalPadding: 6.5,
                            verticalPadding: 1.5
                        ) {
                            groupBySection = false
                        }
                        SelectablePill(
                            title: L.s("按分组", "By Section"),
                            selected: groupBySection,
                            accent: accent,
                            unselectedFill: .clear,
                            fontSize: 9.5,
                            horizontalPadding: 6.5,
                            verticalPadding: 1.5
                        ) {
                            groupBySection = true
                        }
                    }
                    .padding(1.5)
                    .background(Capsule().fill(Color.black.opacity(0.32)))
                    .fixedSize()
                }
            }
            .padding(.horizontal, 6)
        }
    }

    static func resolveAvailableTags(spec: TabSpec, items: [MarkdownPipelineItem]) -> [String] {
        let configured = spec.resolvedFilterTags
        if !configured.isEmpty { return configured }
        let stagePrefixLower: String? = {
            guard spec.resolvedPipelineMode == .tags else { return nil }
            let prefix = spec.markdownPipelineConfig.tagOptions.normalizedPrefix.lowercased()
            return prefix.isEmpty ? nil : "#\(prefix)/"
        }()

        var counts: [String: (label: String, count: Int)] = [:]
        for item in items where !item.isExcluded {
            for tag in item.tags {
                let lower = tag.lowercased()
                if let stagePrefixLower, lower.hasPrefix(stagePrefixLower) { continue }
                if var entry = counts[lower] {
                    entry.count += 1
                    counts[lower] = entry
                } else {
                    counts[lower] = (tag, 1)
                }
            }
        }
        return counts.values
            .sorted {
                if $0.count != $1.count { return $0.count > $1.count }
                return $0.label.localizedStandardCompare($1.label) == .orderedAscending
            }
            .prefix(5)
            .map(\.label)
    }

    static func matches(tag filterTag: String?, item: MarkdownPipelineItem) -> Bool {
        guard let filterTag else { return true }
        let target = filterTag.lowercased()
        return item.tags.contains { $0.lowercased() == target }
    }
}

/// Reusable picker for the target `##` section when capturing new items in tag pipeline mode.
struct PipelineSectionPicker: View {
    let sections: [String]
    let selected: String?
    let accent: Color
    let onSelect: (String) -> Void

    var body: some View {
        if !sections.isEmpty {
            let labelText = selected ?? sections[0]
            DropdownMenuTrigger(
                entries: {
                    sections.map { section in
                        .action(
                            title: section,
                            selected: section.lowercased() == labelText.lowercased()
                        ) {
                            onSelect(section)
                        }
                    }
                },
                helpText: L.s("选择写入的 ## 分组", "Choose target ## section")
            ) { isHovered in
                HStack(spacing: 3.5) {
                    Image(systemName: "folder")
                        .font(.system(size: 8.5, weight: .semibold))
                        .fixedSize()
                    Text(labelText)
                        .font(.system(size: 9.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7, weight: .bold))
                        .fixedSize()
                }
                .foregroundStyle(isHovered ? Theme.text.opacity(0.92) : accent.opacity(0.9))
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2)
                .background(Capsule().fill(accent.opacity(isHovered ? 0.18 : 0.12)))
                .frame(maxWidth: 188, alignment: .leading)
            }
        }
    }
}

enum PipelineStageStyle {
    private static let activePalette: [Color] = [Theme.cyan, Theme.green, Theme.amber, Theme.violet]

    static func color(stageIndex: Int?, stageCount: Int, isDone: Bool, fallback: Color) -> Color {
        if isDone { return Theme.taskDone }
        guard stageCount > 1, let idx = stageIndex else { return fallback }
        if idx == 0 { return Theme.dim }
        let activeCount = stageCount - 1
        let pos = activeCount <= 1
            ? 0
            : min(
                activePalette.count - 1,
                Int(round(Double(idx - 1) / Double(activeCount - 1) * Double(activePalette.count - 1)))
            )
        return activePalette[pos]
    }

    static func displayOrder(stageCount: Int, isTagMode: Bool) -> [Int] {
        guard isTagMode, stageCount > 2 else {
            return Array(0..<stageCount)
        }
        return Array(1..<stageCount) + [0]
    }
}
