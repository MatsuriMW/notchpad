import AppKit
import SwiftUI
import UniformTypeIdentifiers
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Settings card for binding pipeline (Ideas) modules to custom Markdown files.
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
                        "绑定 Markdown 文件后，按「## 阶段名」读写完整流水线（兼容无标题纯列表）；未绑定时继续使用 Apple 提醒事项。",
                        "When bound to a Markdown file, stages sync by '## Heading' (also supports flat bullet lists). Unbind to use Apple Reminders."
                    ))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.faint)
                }
            }
        }
    }

    private func row(rawIndex: Int, tab: TabSpec) -> some View {
        let resolvedPath = tab.resolvedPipelineFilePath(obsidian: model.config.obsidian)
        let color = model.accent(for: tab, rawIndex: rawIndex)

        return HStack(spacing: 8) {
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
                    stages: (tab.stages ?? []).map(\.title),
                    doneTitle: tab.resolvedDoneTitle,
                    showDone: tab.showDone ?? true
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
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(0.28))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 0.8)
                )
        )
    }

    private func defaultDirectoryURL(currentPath: String?) -> URL {
        if let currentPath {
            let parent = URL(fileURLWithPath: currentPath).deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: parent.path) { return parent }
        }
        if let vault = model.config.obsidian?.resolvedVaultPath,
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
            let headings = (tab.stages ?? []).map { "## \($0.title)\n" }
                + ((tab.showDone ?? true) ? ["## \(tab.resolvedDoneTitle)\n"] : [])
            let template = headings.joined(separator: "\n")
            try? template.write(to: url, atomically: true, encoding: .utf8)
        }
        model.setPipelineFile(at: rawIndex, path: url.path)
    }
}
