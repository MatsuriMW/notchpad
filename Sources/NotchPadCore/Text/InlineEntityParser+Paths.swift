import Foundation

extension InlineEntityParser {
    private static let knownRootDirs: Set<String> = [
        "users", "applications", "library", "system", "volumes",
        "tmp", "var", "etc", "opt", "usr", "bin", "sbin", "private", "dev", "home",
    ]

    private static let knownDotfiles: Set<String> = [
        ".gitignore", ".gitattributes", ".env", ".env.local", ".env.example",
        ".zshrc", ".bashrc", ".vimrc", ".npmrc", ".editorconfig",
        ".swiftlint.yml", ".coderabbit.yaml", ".coderabbit.yml", ".ds_store",
    ]

    /// Extensions safe to match as bare filenames without a slash or backticks.
    /// Excludes common TLDs (`com`/`org`/`net`/`io`/`ai`/`dev`/`cn`/`co`/`me`/`gg`/`xyz`),
    /// single-letter extensions (`c`/`h`/`m`/`r`), and ambiguous code words (`key`).
    private static let bareSafeExtensions: Set<String> = [
        "md", "markdown", "mdx", "txt", "rtf", "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "csv", "tsv",
        "json", "jsonc", "yaml", "yml", "toml", "ini", "cfg", "conf", "xml", "plist", "sql",
        "swift", "ts", "tsx", "js", "jsx", "mjs", "cjs", "py", "pyi", "rb", "go", "rs", "kt", "kts",
        "java", "scala", "cpp", "cc", "cxx", "hpp", "hh", "mm", "cs", "fs", "php", "lua", "zig", "nim", "vue", "svelte",
        "sh", "zsh", "bash", "fish", "ps1", "bat", "cmd",
        "html", "htm", "css", "scss", "sass", "less", "svg",
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "avif", "ico", "icns", "tiff",
        "mp3", "wav", "m4a", "aac", "ogg", "opus", "flac", "mp4", "mov", "webm", "mkv", "avi",
        "zip", "tar", "gz", "tgz", "7z", "rar", "dmg", "pkg", "app", "ipa", "apk", "wasm", "log",
        "lock", "patch", "diff", "proto", "graphql", "gql", "dockerfile", "makefile", "gradle", "entitlements",
        "xcodeproj", "xcworkspace", "storyboard", "xib", "strings", "xcstrings",
    ]

    /// Additional extensions allowed inside explicit paths, Markdown links, or backticks.
    private static let explicitOnlyExtensions: Set<String> = [
        "c", "h", "m", "r", "org", "key", "env", "bak", "tmp", "bin", "out", "so", "dylib", "a", "o",
        "pem", "crt", "cer", "p12", "pub", "sqlite", "db", "canvas", "base", "excalidraw", "tex", "bib", "epub",
    ]

    private static let allKnownExtensions: Set<String> = bareSafeExtensions.union(explicitOnlyExtensions)

    // MARK: - 5. Bare File Path

    static func matchBareFilePath(in text: String, from start: String.Index, prevChar: Character?) -> (path: ParsedFilePath, end: String.Index)? {
        let ch = text[start]
        var startsPrefixed = false
        if ch == "/" {
            let next = nextIndex(in: text, after: start)
            startsPrefixed = (next == nil || text[next!] != "/")
        } else if ch == "~" {
            if let next = nextIndex(in: text, after: start), text[next] == "/" {
                startsPrefixed = true
            }
        } else if ch == "." {
            if let n1 = nextIndex(in: text, after: start) {
                if text[n1] == "/" {
                    startsPrefixed = true
                } else if text[n1] == ".", let n2 = nextIndex(in: text, after: n1), text[n2] == "/" {
                    startsPrefixed = true
                }
            }
        }

        if startsPrefixed {
            guard isValidLeftBoundary(prevChar: prevChar, allowCJKBefore: true) else { return nil }
            // Avoid matching inside URL paths or already-joined slashes like `foo/bar`
            if let prev = prevChar {
                if prev == ":" || prev == "/" || (prev.isASCII && (prev.isLetter || prev.isNumber)) {
                    return nil
                }
            }
            let scanned = scanBarePathTokenEnd(in: text, from: start)
            let rawToken = String(text[start..<scanned.end])
            guard let cleaned = trimTrailingPathPunctuation(rawToken), !cleaned.isEmpty else { return nil }
            let finalEnd = text.index(start, offsetBy: cleaned.count)
            guard isValidRightBoundary(in: text, at: finalEnd, isDirectory: cleaned.hasSuffix("/")) else { return nil }
            guard let fp = classifyPrefixedPath(cleaned, raw: cleaned, alias: nil, fromBackticks: false) else {
                return nil
            }
            return (fp, finalEnd)
        }

        // Form B: unprefixed relative path (must start with valid path stem character)
        guard isPathStemStart(ch) else { return nil }
        let startsWithCJK = isCJKScalar(ch)
        guard isValidLeftBoundary(prevChar: prevChar, allowCJKBefore: !startsWithCJK) else { return nil }
        if let prev = prevChar {
            if prev == "/" || prev == "@" || prev == "." || (prev.isASCII && (prev.isLetter || prev.isNumber || prev == "_")) {
                return nil
            }
        }

        let scanned = scanBarePathTokenEnd(in: text, from: start)
        guard scanned.sawSlash else { return nil }
        let rawToken = String(text[start..<scanned.end])
        guard let cleaned = trimTrailingPathPunctuation(rawToken),
              cleaned.contains("/")
        else { return nil }

        // Avoid swallowing a bare relative path whose stem is purely CJK right after a CJK char;
        // e.g. `打开 日记/2026_12_23.md` matches cleanly.
        let finalEnd = text.index(start, offsetBy: cleaned.count)
        let isDir = cleaned.hasSuffix("/")
        guard isValidRightBoundary(in: text, at: finalEnd, isDirectory: isDir) else { return nil }
        guard let fp = classifyUnprefixedRelativePath(cleaned, raw: cleaned, alias: nil, fromBackticks: false) else {
            return nil
        }
        return (fp, finalEnd)
    }

    static func classifyExplicitPath(_ candidate: String, raw: String, alias: String?, fromBackticks: Bool) -> ParsedFilePath? {
        guard !candidate.isEmpty, !candidate.contains("://") else { return nil }
        if fromBackticks && looksLikeShellCommand(candidate) { return nil }
        if let fp = classifyPrefixedPath(candidate, raw: raw, alias: alias, fromBackticks: fromBackticks) {
            return fp
        }
        return classifyUnprefixedRelativePath(candidate, raw: raw, alias: alias, fromBackticks: fromBackticks)
    }

    private static func scanBarePathTokenEnd(in text: String, from start: String.Index) -> (end: String.Index, sawSlash: Bool) {
        var idx = start
        var segmentHasASCII = false
        var segmentHasDot = false
        var segmentStartedWithCJK = false
        var isSegmentStart = true
        var sawSlash = false
        while idx < text.endIndex {
            let ch = text[idx]
            if ch == "/" {
                sawSlash = true
                segmentHasASCII = false
                segmentHasDot = false
                segmentStartedWithCJK = false
                isSegmentStart = true
                idx = text.index(after: idx)
                continue
            }
            if ch.isASCII && (ch.isLetter || ch.isNumber || "._-+@~:".contains(ch)) {
                if segmentStartedWithCJK && ch.isLetter && !segmentHasDot {
                    // Stop before ASCII letters glued after a CJK segment without a dot (e.g. `日记foo`).
                    break
                }
                if ch == "." { segmentHasDot = true }
                segmentHasASCII = true
                isSegmentStart = false
                idx = text.index(after: idx)
                continue
            }
            if isCJKScalar(ch) {
                if !isSegmentStart && segmentHasASCII {
                    // Stop before trailing CJK prose glued onto an ASCII segment (e.g. `Theme.swift:18与SPEC.md`).
                    break
                }
                if isSegmentStart {
                    segmentStartedWithCJK = true
                }
                isSegmentStart = false
                idx = text.index(after: idx)
                continue
            }
            break
        }
        return (idx, sawSlash)
    }

    private static func trimTrailingPathPunctuation(_ raw: String) -> String? {
        var s = raw
        while let last = s.last, last == "." || last == ":" {
            s.removeLast()
        }
        guard !s.isEmpty else { return nil }
        return s
    }

    private static func looksLikeShellCommand(_ text: String) -> Bool {
        guard text.contains(" ") else { return false }
        if text.contains(" && ") || text.contains(" || ") || text.contains(" | ") || text.contains(" ; ") || text.contains(" --") {
            return true
        }
        let tokens = text.split(separator: " ")
        return tokens.contains { $0.hasPrefix("-") && $0.count >= 2 && $0.dropFirst().allSatisfy(\.isLetter) }
    }

    private static func classifyPrefixedPath(_ candidate: String, raw: String, alias: String?, fromBackticks: Bool) -> ParsedFilePath? {
        let prefix: String
        if candidate.hasPrefix("~/") { prefix = "~/" }
        else if candidate.hasPrefix("./") { prefix = "./" }
        else if candidate.hasPrefix("../") { prefix = "../" }
        else if candidate.hasPrefix("/") && !candidate.hasPrefix("//") { prefix = "/" }
        else { return nil }

        let rest = String(candidate.dropFirst(prefix.count))
        guard !rest.isEmpty, !rest.first!.isWhitespace else { return nil }

        let (basePath, line, col) = splitLineColumnSuffix(candidate)
        let isDir = basePath.hasSuffix("/")
        let trimmedBody = String(basePath.dropFirst(prefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmedBody.isEmpty, !basePath.contains("//") else { return nil }

        let segments = trimmedBody.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard segments.allSatisfy({ !$0.isEmpty }) else { return nil }

        // Single-segment `/word`: only allow trailing `/`, known extension, or known Unix/macOS root dir.
        // This guarantees slash commands like `/plan`, `/swarm`, `/outline`, `/goal`, `/compact` stay plain text.
        if prefix == "/", segments.count == 1, !isDir {
            let single = segments[0]
            let lower = single.lowercased()
            let hasExt = hasRecognizedExtension(single, allowExplicit: true) || knownDotfiles.contains(lower)
            if !hasExt && !knownRootDirs.contains(lower) {
                return nil
            }
        }

        // Unbackticked multi-segment paths starting with `/` must not be purely digits like `/12/25`
        if segments.allSatisfy({ $0.allSatisfy(\.isNumber) }) {
            return nil
        }

        return ParsedFilePath(
            path: basePath,
            alias: alias,
            lineNumber: line,
            columnNumber: col,
            isDirectory: isDir,
            raw: raw,
            fromBackticks: fromBackticks
        )
    }

    private static func classifyUnprefixedRelativePath(_ candidate: String, raw: String, alias: String?, fromBackticks: Bool) -> ParsedFilePath? {
        guard candidate.contains("/"), !candidate.contains("://"), !candidate.contains("//") else { return nil }
        let (basePath, line, col) = splitLineColumnSuffix(candidate)
        let isDir = basePath.hasSuffix("/")
        let trimmed = isDir ? String(basePath.dropLast()) : basePath
        let segments = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard segments.count >= 2 || (isDir && segments.count >= 1),
              segments.allSatisfy({ !$0.isEmpty })
        else { return nil }

        // Reject purely numeric segments (e.g. `12/25`, `2026/12/28`)
        if segments.allSatisfy({ $0.allSatisfy(\.isNumber) }) {
            return nil
        }

        guard let last = segments.last else { return nil }
        if isDir {
            // Trailing slash directory path (e.g. `Sources/NotchPad/` or `稿件/`)
            guard line == nil, col == nil else { return nil }
            guard !last.allSatisfy(\.isNumber) else { return nil }
            if fromBackticks && basePath.contains(" ") && segments.count == 1 { return nil }
        } else {
            let lowerLast = last.lowercased()
            let hasExt = hasRecognizedExtension(last, allowExplicit: true) || knownDotfiles.contains(lowerLast)
            guard hasExt else { return nil }
        }

        return ParsedFilePath(
            path: basePath,
            alias: alias,
            lineNumber: line,
            columnNumber: col,
            isDirectory: isDir,
            raw: raw,
            fromBackticks: fromBackticks
        )
    }

    // MARK: - 6. Bare Filename

    static func matchBareFileName(in text: String, from start: String.Index, prevChar: Character?) -> (fileName: ParsedFileName, end: String.Index)? {
        let ch = text[start]
        guard ch == "." || isPathStemStart(ch) else { return nil }

        let startsWithCJK = isCJKScalar(ch)
        if let prev = prevChar {
            if prev == "/" || prev == "@" || prev == "." || (prev.isASCII && (prev.isLetter || prev.isNumber || prev == "_")) {
                return nil
            }
            if startsWithCJK && isCJKScalar(prev) {
                return nil
            }
        }

        var idx = start
        var sawDot = false
        while idx < text.endIndex {
            let c = text[idx]
            if startsWithCJK {
                // CJK-stemmed bare filenames keep scanning CJK/digits/filename punctuation and the `.ext` tail.
                if isCJKScalar(c) || (c.isASCII && (c.isNumber || "._-+:@".contains(c))) {
                    if c == "." { sawDot = true }
                    idx = text.index(after: idx)
                } else if sawDot && c.isASCII && c.isLetter {
                    idx = text.index(after: idx)
                } else {
                    break
                }
            } else {
                // ASCII-stemmed bare filenames stop before CJK prose (e.g. `SPEC.md和config.json`).
                if c.isASCII && (c.isLetter || c.isNumber || "._-+:@".contains(c)) {
                    if c == "." { sawDot = true }
                    idx = text.index(after: idx)
                } else {
                    break
                }
            }
        }
        guard sawDot, idx > start else { return nil }

        var candidate = String(text[start..<idx])
        while let last = candidate.last, last == "." || last == ":" {
            candidate.removeLast()
        }
        guard !candidate.isEmpty else { return nil }

        let (baseName, line, col) = splitLineColumnSuffix(candidate)
        let lowerBase = baseName.lowercased()
        let isValidDotfile = knownDotfiles.contains(lowerBase)
        let isValidExt = !baseName.hasPrefix(".") && hasRecognizedExtension(baseName, allowExplicit: false)
        guard isValidDotfile || isValidExt else { return nil }

        let finalEnd = text.index(start, offsetBy: candidate.count)
        guard isValidRightBoundary(in: text, at: finalEnd, isDirectory: false) else { return nil }

        return (
            ParsedFileName(name: baseName, lineNumber: line, columnNumber: col, raw: candidate, fromBackticks: false),
            finalEnd
        )
    }

    static func classifyExplicitFileName(_ candidate: String, raw: String, fromBackticks: Bool) -> ParsedFileName? {
        guard !candidate.contains("/"), !candidate.contains(" "), !candidate.contains("://") else { return nil }
        let (baseName, line, col) = splitLineColumnSuffix(candidate)
        let lower = baseName.lowercased()
        if knownDotfiles.contains(lower) || (!baseName.hasPrefix(".") && hasRecognizedExtension(baseName, allowExplicit: true)) {
            return ParsedFileName(name: baseName, lineNumber: line, columnNumber: col, raw: raw, fromBackticks: fromBackticks)
        }
        return nil
    }

    // MARK: - Helpers

    private static func hasRecognizedExtension(_ name: String, allowExplicit: Bool) -> Bool {
        guard !name.hasPrefix("."), !name.hasSuffix("."), !name.contains("..") else { return false }
        guard let dot = name.lastIndex(of: ".") else { return false }
        let stem = name[..<dot]
        let ext = name[name.index(after: dot)...].lowercased()
        guard !stem.isEmpty, !ext.isEmpty else { return false }
        let allowed = allowExplicit ? allKnownExtensions : bareSafeExtensions
        return allowed.contains(ext)
    }

    private static func splitLineColumnSuffix(_ raw: String) -> (base: String, line: Int?, column: Int?) {
        guard raw.utf8.contains(0x3A /* : */) else {
            return (raw, nil, nil)
        }
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count >= 3,
           let col = Int(parts[parts.count - 1]), col > 0,
           let line = Int(parts[parts.count - 2]), line > 0 {
            let base = parts.dropLast(2).joined(separator: ":")
            if !base.isEmpty { return (base, line, col) }
        }
        if parts.count >= 2,
           let line = Int(parts[parts.count - 1]), line > 0 {
            let base = parts.dropLast(1).joined(separator: ":")
            if !base.isEmpty { return (base, line, nil) }
        }
        return (raw, nil, nil)
    }

    static func isValidURLLeftBoundary(prevChar: Character?) -> Bool {
        isValidLeftBoundary(prevChar: prevChar, allowCJKBefore: true)
    }

    static func isValidLeftBoundary(prevChar: Character?, allowCJKBefore: Bool) -> Bool {
        guard let prev = prevChar else { return true }
        if prev.isWhitespace || prev.isNewline { return true }
        if openingOrSeparatorPunct.contains(prev) { return true }
        if allowCJKBefore && isCJKScalar(prev) { return true }
        return false
    }

    static func isValidRightBoundary(in text: String, at index: String.Index, isDirectory: Bool) -> Bool {
        guard index < text.endIndex else { return true }
        let next = text[index]
        if next.isASCII && (next.isLetter || next.isNumber || next == "_" || next == "/" || next == "(") {
            return false
        }
        if isDirectory && isCJKScalar(next) {
            return false
        }
        return true
    }

    private static func isPathStemStart(_ ch: Character) -> Bool {
        if ch.isASCII {
            return ch.isLetter || ch.isNumber || ch == "_"
        }
        return isCJKScalar(ch)
    }

    static func isCJKScalar(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first else { return false }
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v)
            || (0x3400...0x4DBF).contains(v)
            || (0x3040...0x30FF).contains(v)
            || (0xAC00...0xD7AF).contains(v)
    }

    static func nextIndex(in text: String, after idx: String.Index) -> String.Index? {
        let next = text.index(after: idx)
        return next < text.endIndex ? next : nil
    }

    static func prevIndex(in text: String, before idx: String.Index) -> String.Index? {
        idx > text.startIndex ? text.index(before: idx) : nil
    }
}
