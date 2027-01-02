import AppKit
import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

extension AppModel {
    private static let allowedWebSchemes: Set<String> = [
        "http", "https", "obsidian", "file", "mailto",
    ]

    func openWebLink(_ link: ParsedWebLink) {
        guard !demo else { return }
        let url: URL?
        if let direct = URL(string: link.urlString) {
            url = direct
        } else if let encoded = link.urlString.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlFragmentAllowed.union(CharacterSet(charactersIn: "%"))) {
            url = URL(string: encoded)
        } else {
            url = nil
        }
        guard let url,
              let scheme = url.scheme?.lowercased(),
              Self.allowedWebSchemes.contains(scheme)
        else { return }
        collapse()
        NSWorkspace.shared.open(url)
    }

    /// Lazily resolves a candidate local file path. Call only from user click actions, never from SwiftUI `body`.
    func resolveExistingFilePath(for rawPath: String, contextFilePath: String? = nil) -> String? {
        let candidates = InlineEntityFormatter.candidateFilePaths(
            for: rawPath,
            contextFilePath: contextFilePath,
            vaultPath: config.obsidian?.resolvedVaultPath,
            diaryFolder: config.obsidian?.resolvedDiaryFolder,
            homeDirectory: NSHomeDirectory()
        )
        let fm = FileManager.default
        return candidates.first { fm.fileExists(atPath: $0) }
    }

    func openOrCopyFilePath(_ fp: ParsedFilePath, contextFilePath: String? = nil) {
        if !demo {
            if let resolved = resolveExistingFilePath(for: fp.path, contextFilePath: contextFilePath) {
                performOpenExistingLocalOrObsidianFile(resolved)
                return
            }
            if let target = InlineEntityFormatter.preferredCreationPath(
                for: fp.path,
                contextFilePath: contextFilePath,
                vaultPath: config.obsidian?.resolvedVaultPath,
                diaryFolder: config.obsidian?.resolvedDiaryFolder,
                homeDirectory: NSHomeDirectory()
            ) {
                promptCreateMissingFile(
                    targetPath: target,
                    displayLabel: fp.copyableText,
                    copyText: fp.copyableText,
                    isDirectory: fp.isDirectory,
                    sourceKind: .generic
                )
                return
            }
        }
        copyEntityText(
            fp.copyableText,
            label: L.s("未找到本地路径，已复制：\(fp.copyableText)", "Path not found locally — copied: \(fp.copyableText)")
        )
    }

    func openOrCopyFileName(_ fn: ParsedFileName, contextFilePath: String? = nil) {
        if !demo {
            if let resolved = resolveExistingFilePath(for: fn.name, contextFilePath: contextFilePath) {
                performOpenExistingLocalOrObsidianFile(resolved)
                return
            }
            if let target = InlineEntityFormatter.preferredCreationPath(
                for: fn.name,
                contextFilePath: contextFilePath,
                vaultPath: config.obsidian?.resolvedVaultPath,
                diaryFolder: config.obsidian?.resolvedDiaryFolder,
                homeDirectory: NSHomeDirectory()
            ) {
                promptCreateMissingFile(
                    targetPath: target,
                    displayLabel: fn.displayText,
                    copyText: fn.displayText,
                    isDirectory: false,
                    sourceKind: .generic
                )
                return
            }
        }
        copyEntityText(
            fn.displayText,
            label: L.s("已复制文件名：\(fn.displayText)", "Copied filename: \(fn.displayText)")
        )
    }

    func promptCreateMissingFile(
        targetPath: String,
        displayLabel: String,
        copyText: String?,
        isDirectory: Bool,
        sourceKind: MissingFileSourceKind
    ) {
        let prompt = MissingFilePrompt(
            targetPath: targetPath,
            displayLabel: displayLabel,
            copyText: copyText,
            isDirectory: isDirectory,
            sourceKind: sourceKind
        )
        pendingMissingFile = prompt
        makeKey()
    }

    func cancelMissingFilePrompt() {
        pendingMissingFile = nil
    }

    func copyPendingMissingFileText() {
        guard let prompt = pendingMissingFile else { return }
        let raw = prompt.copyText ?? prompt.targetPath
        pendingMissingFile = nil
        copyEntityText(raw, label: L.s("已复制路径：\(prompt.displayLabel)", "Copied path: \(prompt.displayLabel)"))
    }

    func confirmCreateMissingFile() {
        guard let prompt = pendingMissingFile else { return }
        let fm = FileManager.default
        let targetURL = URL(fileURLWithPath: prompt.targetPath)
        do {
            if !fm.fileExists(atPath: targetURL.path) {
                if prompt.isDirectory {
                    try fm.createDirectory(at: targetURL, withIntermediateDirectories: true)
                } else {
                    try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let content = Self.initialContent(for: prompt.sourceKind)
                    try content.write(to: targetURL, atomically: true, encoding: .utf8)
                }
            }
        } catch {
            pendingMissingFile = nil
            CaptureToastHUD.shared.show(
                L.s("新建失败：\(error.localizedDescription)", "Couldn't create: \(error.localizedDescription)"),
                isError: true
            )
            return
        }

        pendingMissingFile = nil
        switch prompt.sourceKind {
        case .pinned:
            PinnedFile.invalidate(targetURL.path)
            loadPinned()
        case .pipeline:
            for spec in visibleTabs where spec.type == .pipeline {
                refreshPipelineFile(for: spec, force: true)
            }
        case .generic:
            break
        }
        performOpenExistingLocalOrObsidianFile(targetURL.path)
    }

    private static func initialContent(for sourceKind: MissingFileSourceKind) -> String {
        switch sourceKind {
        case .generic:
            return ""
        case .pinned(let heading):
            let month = Fmt.yearMonth.string(from: Date())
            return L.s(
                "# 目标\n\n## \(heading) (\(month))\n- \n",
                "# Goals\n\n## \(heading) (\(month))\n- \n"
            )
        case .pipeline(let mode, let stages, let doneTitle, let showDone, let initialContent):
            if let custom = initialContent, !custom.isEmpty {
                return custom
            }
            return MarkdownPipelineConfig.initialMarkdownTemplate(
                mode: mode,
                stages: stages,
                doneTitle: doneTitle,
                showDone: showDone,
                defaultSectionTitle: L.s("常规", "General")
            )
        }
    }

    func revealFilePathInFinder(_ fp: ParsedFilePath, contextFilePath: String? = nil) {
        guard !demo else { return }
        guard let resolved = resolveExistingFilePath(for: fp.path, contextFilePath: contextFilePath) else {
            copyEntityText(
                fp.copyableText,
                label: L.s("未找到本地路径，已复制：\(fp.copyableText)", "Path not found locally — copied: \(fp.copyableText)")
            )
            return
        }
        collapse()
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: resolved)])
    }

    func copyEntityText(_ raw: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(raw, forType: .string)
        CaptureToastHUD.shared.show(label)
    }
}
