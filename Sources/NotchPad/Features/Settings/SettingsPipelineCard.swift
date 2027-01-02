import AppKit
import SwiftUI
import UniformTypeIdentifiers
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Settings card for binding pipeline (Ideas) modules to custom Markdown files and configuring headings vs inline tag mode.
struct SettingsPipelineCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let pipelineTabs = Array(model.config.tabs.enumerated()).filter { $0.element.type == .pipeline }
        if !pipelineTabs.isEmpty {
            SettingsCard(title: L.s("流水线文件绑定", "Pipeline File Binding"), icon: "doc.text") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(pipelineTabs, id: \.offset) { rawIndex, tab in
                        row(rawIndex: rawIndex, tab: tab)
                    }
                    Text(L.s(
                        "支持按「## 阶段名」搬移、原地改写「#prefix/阶段」标签，或单文件「清单」模式（- [ ] / - [x]）；路径支持 {{YYYY}}/{{MM}} 按月自动切换，未绑定时使用 Apple 提醒事项。",
                        "Sync by '## Heading', in-place '#prefix/stage' tags, or flat 'Checklist' (- [ ] / - [x]). Paths support {{YYYY}}/{{MM}} monthly templates. Unbind to use Apple Reminders."
                    ))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.faint)
                }
            }
        }
    }

    private func row(rawIndex: Int, tab: TabSpec) -> some View {
        let resolvedPath = model.resolvedPipelineFilePath(for: tab)
        let color = model.accent(for: tab, rawIndex: rawIndex)

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(tab.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if let bound = tab.boundFile {
                        PathDisplayLabel(
                            rawPath: bound,
                            fontSize: 10,
                            directoryColor: Theme.faint,
                            fileColor: Theme.text.opacity(0.82),
                            maxDirectoryLength: 28
                        )
                        .help(resolvedPath ?? bound)
                    } else {
                        Text(L.s("Apple 提醒事项", "Apple Reminders"))
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.faint)
                    }
                }

                Spacer(minLength: 6)

                Button { chooseExistingFile(rawIndex: rawIndex, currentPath: resolvedPath) } label: {
                    Text(L.s("选择文件…", "Choose…"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.text.opacity(0.9))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(Theme.field))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                Button { createNewFile(rawIndex: rawIndex, tab: tab, currentPath: resolvedPath) } label: {
                    Text(L.s("新建…", "New…"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.dim)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(Theme.field))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                if let resolvedPath {
                    let sourceKind = MissingFileSourceKind.pipeline(
                        mode: tab.resolvedPipelineMode,
                        stages: (tab.stages ?? []).map(\.title),
                        doneTitle: tab.resolvedDoneTitle,
                        showDone: tab.showDone ?? true,
                        initialContent: tab.resolvedNewFileContent(for: model.resolvedPipelineMonth(for: tab), boundary: model.diaryDayBoundary)
                    )
                    Button { model.openLocalOrObsidianFile(resolvedPath, sourceKind: sourceKind, displayLabel: (resolvedPath as NSString).lastPathComponent) } label: {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Theme.dim)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Theme.field))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(L.s("打开绑定文件", "Open bound file"))

                    Button { model.setPipelineFile(at: rawIndex, path: nil) } label: {
                        Text(L.s("解绑", "Unbind"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.amber)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(Theme.amber.opacity(0.14)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(L.s("解除文件绑定，切回 Apple 提醒事项", "Unbind and revert to Apple Reminders"))
                }
            }

            if tab.boundFile != nil {
                Divider().overlay(Theme.hairline)
                modeConfigSection(rawIndex: rawIndex, tab: tab, accent: color)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(0.28))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 0.8)
                )
        )
    }

    private func modeConfigSection(rawIndex: Int, tab: TabSpec, accent: Color) -> some View {
        let mode = tab.resolvedPipelineMode
        let isTagMode = mode == .tags
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(L.s("同步模式", "Mode"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.dim)
                SelectablePill(
                    title: L.s("按标题", "By Headings"),
                    selected: mode == .headings,
                    accent: accent,
                    fontSize: 10,
                    horizontalPadding: 7.5,
                    verticalPadding: 2
                ) {
                    model.updatePipelineTab(at: rawIndex) { $0.pipelineMode = nil }
                }
                SelectablePill(
                    title: L.s("按标签", "By Tags"),
                    selected: isTagMode,
                    accent: accent,
                    fontSize: 10,
                    horizontalPadding: 7.5,
                    verticalPadding: 2
                ) {
                    model.updatePipelineTab(at: rawIndex) { spec in
                        spec.pipelineMode = .tags
                        if (spec.stageTagPrefix ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            spec.stageTagPrefix = "status"
                        }
                    }
                }
                SelectablePill(
                    title: L.s("清单", "Checklist"),
                    selected: mode == .checklist,
                    accent: accent,
                    fontSize: 10,
                    horizontalPadding: 7.5,
                    verticalPadding: 2
                ) {
                    model.updatePipelineTab(at: rawIndex) { $0.pipelineMode = .checklist }
                }
                Spacer(minLength: 4)
                presetMenu(rawIndex: rawIndex)
            }

            if isTagMode {
                HStack(spacing: 6) {
                    Text(L.s("标签前缀", "Tag Prefix"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.dim)
                    TextField("status", text: prefixBinding(rawIndex: rawIndex, tab: tab))
                        .textFieldStyle(.plain)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .frame(width: 96)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.field))
                    Text("#\(tab.markdownPipelineConfig.tagOptions.normalizedPrefix)/…")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.faint)
                        .lineLimit(1)
                    Spacer()
                }

                stagesEditor(rawIndex: rawIndex, tab: tab, accent: accent)
            }
        }
    }

    private func presetMenu(rawIndex: Int) -> some View {
        DropdownMenuTrigger(
            entries: {
                [
                    .action(title: L.s("预设：通用任务流水线", "Preset: General Task Pipeline")) {
                        applyPreset(rawIndex: rawIndex, kind: .general)
                    },
                    .action(title: L.s("预设：内容创作流水线", "Preset: Content Creation Pipeline")) {
                        applyPreset(rawIndex: rawIndex, kind: .content)
                    },
                ]
            },
            helpText: L.s("应用通用流水线阶段预设", "Apply a generic pipeline stage preset")
        ) { isHovered in
            HStack(spacing: 3) {
                Text(L.s("通用预设", "Presets"))
                    .font(.system(size: 9.5, weight: .medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
            }
            .foregroundStyle(isHovered ? Theme.text.opacity(0.92) : Theme.dim)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(Theme.field))
            .fixedSize()
        }
    }

    private func stagesEditor(rawIndex: Int, tab: TabSpec, accent: Color) -> some View {
        let stages = tab.stages ?? []
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(stages.enumerated()), id: \.offset) { stageIdx, stage in
                HStack(spacing: 5) {
                    TextField(L.s("阶段名", "Stage"), text: stageTitleBinding(rawIndex: rawIndex, stageIndex: stageIdx, current: stage.title))
                        .textFieldStyle(.plain)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(Theme.field))

                    TextField(L.s("标签名（可选）", "Tag (optional)"), text: stageTagBinding(rawIndex: rawIndex, stageIndex: stageIdx, current: stage.tag ?? ""))
                        .textFieldStyle(.plain)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.dim)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .frame(width: 112)
                        .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(Theme.field))

                    if stages.count > 1 {
                        Button {
                            model.updatePipelineTab(at: rawIndex) { spec in
                                guard var list = spec.stages, list.indices.contains(stageIdx) else { return }
                                list.remove(at: stageIdx)
                                spec.stages = list
                            }
                        } label: {
                            Image(systemName: "minus.circle")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.faint)
                                .frame(width: 16, height: 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Button {
                model.updatePipelineTab(at: rawIndex) { spec in
                    var list = spec.stages ?? []
                    list.append(ListSpec(title: L.s("新阶段", "Stage")))
                    spec.stages = list
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "plus")
                        .font(.system(size: 8.5, weight: .bold))
                    Text(L.s("添加阶段", "Add Stage"))
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(accent.opacity(0.9))
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2)
                .background(Capsule().fill(accent.opacity(0.12)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private enum PipelinePresetKind {
        case general
        case content
    }

    private func applyPreset(rawIndex: Int, kind: PipelinePresetKind) {
        model.updatePipelineTab(at: rawIndex) { spec in
            spec.pipelineMode = .tags
            spec.stageTagPrefix = "status"
            spec.omitFirstStageTag = true
            spec.excludedStageTags = ["archived"]
            spec.showDone = true
            switch kind {
            case .general:
                spec.stages = [
                    ListSpec(title: L.s("待规划", "Backlog"), tag: "backlog"),
                    ListSpec(title: L.s("进行中", "In Progress"), tag: "in-progress"),
                    ListSpec(title: L.s("待确认", "Review"), tag: "review"),
                ]
                spec.doneTitle = L.s("已完成", "Done")
                spec.filterTags = nil
            case .content:
                spec.stages = [
                    ListSpec(title: L.s("初稿", "Draft"), tag: "draft"),
                    ListSpec(title: L.s("制作中", "In Progress"), tag: "in-progress"),
                    ListSpec(title: L.s("已录制", "Recorded"), tag: "recorded"),
                ]
                spec.doneTitle = L.s("已发布", "Published")
                spec.filterTags = ["#video", "#article"]
            }
        }
    }

    private func prefixBinding(rawIndex: Int, tab: TabSpec) -> Binding<String> {
        Binding(
            get: { tab.stageTagPrefix ?? "status" },
            set: { next in
                model.updatePipelineTab(at: rawIndex) { spec in
                    let trimmed = next.trimmingCharacters(in: .whitespacesAndNewlines)
                    spec.stageTagPrefix = trimmed.isEmpty ? "status" : trimmed
                }
            }
        )
    }

    private func stageTitleBinding(rawIndex: Int, stageIndex: Int, current: String) -> Binding<String> {
        Binding(
            get: { current },
            set: { next in
                model.updatePipelineTab(at: rawIndex) { spec in
                    guard var list = spec.stages, list.indices.contains(stageIndex) else { return }
                    list[stageIndex].title = next
                    spec.stages = list
                }
            }
        )
    }

    private func stageTagBinding(rawIndex: Int, stageIndex: Int, current: String) -> Binding<String> {
        Binding(
            get: { current },
            set: { next in
                model.updatePipelineTab(at: rawIndex) { spec in
                    guard var list = spec.stages, list.indices.contains(stageIndex) else { return }
                    let trimmed = next.trimmingCharacters(in: .whitespacesAndNewlines)
                    list[stageIndex].tag = trimmed.isEmpty ? nil : trimmed
                    spec.stages = list
                }
            }
        )
    }

    private func defaultDirectoryURL(currentPath: String?) -> URL {
        if let currentPath {
            let parent = URL(fileURLWithPath: currentPath).deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: parent.path) { return parent }
        }
        if let vault = model.diarySource.obsidianSpec?.resolvedVaultPath,
           FileManager.default.fileExists(atPath: vault) {
            return URL(fileURLWithPath: vault, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    private func chooseExistingFile(rawIndex: Int, currentPath: String?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var types: [UTType] = [.plainText]
        if let md = UTType(filenameExtension: "md") { types.append(md) }
        if let markdown = UTType(filenameExtension: "markdown") { types.append(markdown) }
        panel.allowedContentTypes = types
        panel.directoryURL = defaultDirectoryURL(currentPath: currentPath)

        model.pickingFile = true
        // lint-allow: focus-ownership -- bring native file picker modal to front
        NSApp.activate(ignoringOtherApps: true)
        let response = panel.runModal()
        model.pickingFile = false
        model.makeKey()

        if response == .OK, let url = panel.url {
            model.setPipelineFile(at: rawIndex, path: url.path)
        }
    }

    private func createNewFile(rawIndex: Int, tab: TabSpec, currentPath: String?) {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        var types: [UTType] = [.plainText]
        if let md = UTType(filenameExtension: "md") { types.insert(md, at: 0) }
        panel.allowedContentTypes = types
        panel.directoryURL = defaultDirectoryURL(currentPath: currentPath)
        panel.nameFieldStringValue = "\(tab.title).md"

        model.pickingFile = true
        // lint-allow: focus-ownership -- bring native file picker modal to front
        NSApp.activate(ignoringOtherApps: true)
        let response = panel.runModal()
        model.pickingFile = false
        model.makeKey()

        guard response == .OK, let url = panel.url else { return }
        if !FileManager.default.fileExists(atPath: url.path) {
            let customTemplate = tab.resolvedNewFileContent(
                for: model.resolvedPipelineMonth(for: tab),
                boundary: model.diaryDayBoundary
            ).flatMap { $0.isEmpty ? nil : $0 }
            let template = customTemplate ?? MarkdownPipelineConfig.initialMarkdownTemplate(
                mode: tab.resolvedPipelineMode,
                stages: (tab.stages ?? []).map(\.title),
                doneTitle: tab.resolvedDoneTitle,
                showDone: tab.showDone ?? true,
                defaultSectionTitle: L.s("常规", "General")
            )
            try? template.write(to: url, atomically: true, encoding: .utf8)
        }
        model.setPipelineFile(at: rawIndex, path: url.path)
    }
}
