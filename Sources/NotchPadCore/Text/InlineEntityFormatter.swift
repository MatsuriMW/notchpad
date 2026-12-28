import Foundation

/// Smart display compaction and pure-Foundation local path resolution for parsed inline entities.
public enum InlineEntityFormatter {
    public static func formatWebLink(_ link: ParsedWebLink, maxLength: Int = 38) -> FormattedWebLink {
        if let label = link.label, !label.isEmpty {
            return FormattedWebLink(displayText: label)
        }

        let raw = link.urlString
        let lower = raw.lowercased()

        if lower.hasPrefix("mailto:") {
            return FormattedWebLink(displayText: String(raw.dropFirst("mailto:".count)))
        }

        if lower.hasPrefix("file://") {
            let pathPart = URL(string: raw)?.path ?? String(raw.dropFirst("file://".count))
            let decoded = pathPart.removingPercentEncoding ?? pathPart
            let compact = formatRawPath(decoded, maxDirectoryLength: max(12, maxLength / 2)).fullCompactText
            return FormattedWebLink(displayText: compact.isEmpty ? raw : compact)
        }

        if lower.hasPrefix("obsidian://") {
            if let comps = URLComponents(string: raw) {
                if let file = comps.queryItems?.first(where: { $0.name == "file" })?.value, !file.isEmpty {
                    let clean = (file as NSString).lastPathComponent
                    return FormattedWebLink(displayText: "obsidian › \(clean.isEmpty ? file : clean)")
                }
                if let path = comps.queryItems?.first(where: { $0.name == "path" })?.value, !path.isEmpty {
                    let clean = (path as NSString).lastPathComponent
                    return FormattedWebLink(displayText: "obsidian › \(clean.isEmpty ? path : clean)")
                }
            }
            return FormattedWebLink(displayText: truncateEnd(raw, maxLength: maxLength))
        }

        var display = raw
        if let schemeRange = display.range(of: "://") {
            display = String(display[schemeRange.upperBound...])
        }
        if display.lowercased().hasPrefix("www.") {
            display = String(display.dropFirst(4))
        }

        // Split off query/fragment so noisy tracking params stay out of compact inline views.
        let hashSplit = display.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let beforeHash = String(hashSplit[0])
        let querySplit = beforeHash.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        var base = String(querySplit[0])
        let query = querySplit.count > 1 ? String(querySplit[1]) : nil

        while base.hasSuffix("/") {
            base.removeLast()
        }

        if let query, !query.isEmpty {
            let withQuery = "\(base)?\(query)"
            if withQuery.count <= maxLength && query.count <= 14 {
                return FormattedWebLink(displayText: withQuery)
            }
        }

        if base.count <= maxLength {
            return FormattedWebLink(displayText: base)
        }

        let parts = base.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2 else {
            return FormattedWebLink(displayText: truncateEnd(base, maxLength: maxLength))
        }

        let host = parts[0]
        if parts.count >= 3 {
            let tail2 = parts.suffix(2).joined(separator: "/")
            let candidate2 = "\(host)/…/\(tail2)"
            if candidate2.count <= maxLength {
                return FormattedWebLink(displayText: candidate2)
            }
        }
        let tail1 = parts.last ?? ""
        let candidate1 = "\(host)/…/\(tail1)"
        if candidate1.count <= maxLength {
            return FormattedWebLink(displayText: candidate1)
        }
        return FormattedWebLink(displayText: truncateEnd(candidate1, maxLength: maxLength))
    }

    public static func formatFilePath(_ fp: ParsedFilePath, maxDirectoryLength: Int = 24) -> FormattedPathParts {
        if let alias = fp.alias, !alias.isEmpty {
            return FormattedPathParts(directoryPrefix: "", fileName: alias, lineSuffix: fp.lineSuffix)
        }
        return formatRawPath(
            fp.path,
            isDirectory: fp.isDirectory,
            lineSuffix: fp.lineSuffix,
            maxDirectoryLength: maxDirectoryLength
        )
    }

    public static func formatRawPath(
        _ rawPath: String,
        isDirectory: Bool = false,
        lineSuffix: String? = nil,
        maxDirectoryLength: Int = 24
    ) -> FormattedPathParts {
        guard !rawPath.isEmpty else {
            return FormattedPathParts(directoryPrefix: "", fileName: "", lineSuffix: lineSuffix)
        }

        let trailingSlash = isDirectory || rawPath.hasSuffix("/")
        let rootPrefix: String
        if rawPath.hasPrefix("~/") { rootPrefix = "~/" }
        else if rawPath.hasPrefix("./") { rootPrefix = "./" }
        else if rawPath.hasPrefix("../") { rootPrefix = "../" }
        else if rawPath.hasPrefix("/") { rootPrefix = "/" }
        else { rootPrefix = "" }

        let body = String(rawPath.dropFirst(rootPrefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !body.isEmpty else {
            return FormattedPathParts(directoryPrefix: "", fileName: rootPrefix.isEmpty ? rawPath : rootPrefix, lineSuffix: lineSuffix)
        }

        let components = body.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard let last = components.last else {
            return FormattedPathParts(directoryPrefix: "", fileName: rawPath, lineSuffix: lineSuffix)
        }

        let leaf = trailingSlash ? "\(last)/" : last
        let dirComponents = Array(components.dropLast())

        if dirComponents.isEmpty {
            return FormattedPathParts(directoryPrefix: rootPrefix, fileName: leaf, lineSuffix: lineSuffix)
        }

        let fullDir = rootPrefix + dirComponents.joined(separator: "/") + "/"
        if dirComponents.count <= 2 && fullDir.count <= maxDirectoryLength {
            return FormattedPathParts(directoryPrefix: fullDir, fileName: leaf, lineSuffix: lineSuffix)
        }

        let parent = dirComponents.last!
        let compactLead: String
        if !rootPrefix.isEmpty {
            compactLead = "\(rootPrefix)…/"
        } else if dirComponents.count >= 3 {
            compactLead = "\(dirComponents[0])/…/"
        } else {
            compactLead = "…/"
        }

        let foldedParent = "\(compactLead)\(parent)/"
        if foldedParent.count <= maxDirectoryLength || parent.count <= 10 {
            return FormattedPathParts(directoryPrefix: foldedParent, fileName: leaf, lineSuffix: lineSuffix)
        }

        // Before truncating the immediate parent directory name, drop any leading segment (`first/` or root)
        // to avoid ugly double ellipses like `Sources/…/Infrastruct…/`.
        let bareFolded = "…/\(parent)/"
        if bareFolded.count <= maxDirectoryLength {
            return FormattedPathParts(directoryPrefix: bareFolded, fileName: leaf, lineSuffix: lineSuffix)
        }

        let budget = max(6, maxDirectoryLength - 3)
        let clippedParent = truncateEnd(parent, maxLength: budget)
        return FormattedPathParts(directoryPrefix: "…/\(clippedParent)/", fileName: leaf, lineSuffix: lineSuffix)
    }

    /// Resolves candidate standardized absolute paths without touching the filesystem.
    public static func candidateFilePaths(
        for rawPath: String,
        contextFilePath: String?,
        vaultPath: String?,
        diaryFolder: String?,
        homeDirectory: String
    ) -> [String] {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var rawCandidates: [String] = []
        if trimmed == "~" {
            rawCandidates.append(homeDirectory)
        } else if trimmed.hasPrefix("~/") {
            let rel = String(trimmed.dropFirst(2))
            rawCandidates.append(URL(fileURLWithPath: homeDirectory, isDirectory: true).appendingPathComponent(rel).path)
        } else if trimmed.hasPrefix("/") {
            rawCandidates.append(trimmed)
        } else {
            if let contextFilePath, !contextFilePath.isEmpty {
                let parent = URL(fileURLWithPath: contextFilePath).deletingLastPathComponent()
                rawCandidates.append(parent.appendingPathComponent(trimmed).path)
            }
            if let vaultPath, !vaultPath.isEmpty {
                let vaultURL = URL(fileURLWithPath: vaultPath, isDirectory: true)
                rawCandidates.append(vaultURL.appendingPathComponent(trimmed).path)
                if let diaryFolder, !diaryFolder.isEmpty {
                    rawCandidates.append(vaultURL.appendingPathComponent(diaryFolder, isDirectory: true).appendingPathComponent(trimmed).path)
                }
            }
        }

        var seen = Set<String>()
        var result: [String] = []
        for path in rawCandidates {
            let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
            if seen.insert(standardized).inserted {
                result.append(standardized)
            }
        }
        return result
    }

    /// Returns the preferred absolute path for creating a missing file referenced inline.
    /// Rejects relative or `~/` paths whose standardized target escapes their owning root.
    public static func preferredCreationPath(
        for rawPath: String,
        contextFilePath: String?,
        vaultPath: String?,
        diaryFolder: String?,
        homeDirectory: String
    ) -> String? {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        guard let candidate = candidateFilePaths(
            for: trimmed,
            contextFilePath: contextFilePath,
            vaultPath: vaultPath,
            diaryFolder: diaryFolder,
            homeDirectory: homeDirectory
        ).first else {
            return nil
        }

        if trimmed == "~" || trimmed.hasPrefix("~/") {
            return isWithinRoot(candidate, root: homeDirectory) ? candidate : nil
        }
        if trimmed.hasPrefix("/") {
            return candidate
        }

        // Relative paths must stay inside the configured vault when present, or the context file's parent directory.
        var allowedRoots: [String] = []
        if let vaultPath, !vaultPath.isEmpty {
            allowedRoots.append(vaultPath)
        }
        if let contextFilePath, !contextFilePath.isEmpty {
            allowedRoots.append(URL(fileURLWithPath: contextFilePath).deletingLastPathComponent().path)
        }
        guard !allowedRoots.isEmpty else { return nil }
        return allowedRoots.contains(where: { isWithinRoot(candidate, root: $0) }) ? candidate : nil
    }

    private static func isWithinRoot(_ candidatePath: String, root: String) -> Bool {
        let standardizedRoot = URL(fileURLWithPath: root).standardizedFileURL.path
        let standardizedCandidate = URL(fileURLWithPath: candidatePath).standardizedFileURL.path
        if standardizedRoot == "/" {
            return standardizedCandidate.hasPrefix("/")
        }
        return standardizedCandidate == standardizedRoot || standardizedCandidate.hasPrefix(standardizedRoot + "/")
    }

    private static func truncateEnd(_ text: String, maxLength: Int) -> String {
        let limit = max(4, maxLength)
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)) + "…"
    }
}
