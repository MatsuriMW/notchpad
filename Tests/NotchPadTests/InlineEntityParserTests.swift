import XCTest
@testable import NotchPadCore

final class InlineEntityParserTests: XCTestCase {
    func testEmptyPlainAndWikiLinkPrecedence() {
        XCTAssertEqual(InlineEntityParser.parse(""), [])
        XCTAssertEqual(InlineEntityParser.parse("纯文本待办"), [.plain("纯文本待办")])

        let wikiWithPath = InlineEntityParser.parse("打开 [[2026_12_23.md]] 和 [[dir/note|别名]]")
        XCTAssertEqual(wikiWithPath, [
            .plain("打开 "),
            .wikiLink(WikiLink(target: "2026_12_23.md", raw: "[[2026_12_23.md]]")),
            .plain(" 和 "),
            .wikiLink(WikiLink(target: "dir/note", alias: "别名", raw: "[[dir/note|别名]]")),
        ])

        let unclosedWikiWithURL = InlineEntityParser.parse("[[abc https://example.com/x")
        XCTAssertEqual(unclosedWikiWithURL, [
            .plain("[[abc "),
            .webLink(ParsedWebLink(label: nil, urlString: "https://example.com/x", raw: "https://example.com/x", isCustomScheme: false)),
        ])
    }

    func testBacktickClassification() {
        let input = "读 `~/Library/Application Support/NotchPad/config.json`，改 `Theme.swift:42` 和 `main.c`，跑 `swift test`，保留未闭合 `foo"
        let segments = InlineEntityParser.parse(input)

        XCTAssertEqual(segments, [
            .plain("读 "),
            .filePath(ParsedFilePath(
                path: "~/Library/Application Support/NotchPad/config.json",
                alias: nil,
                lineNumber: nil,
                columnNumber: nil,
                isDirectory: false,
                raw: "`~/Library/Application Support/NotchPad/config.json`",
                fromBackticks: true
            )),
            .plain("，改 "),
            .fileName(ParsedFileName(
                name: "Theme.swift",
                lineNumber: 42,
                columnNumber: nil,
                raw: "`Theme.swift:42`",
                fromBackticks: true
            )),
            .plain(" 和 "),
            .fileName(ParsedFileName(
                name: "main.c",
                lineNumber: nil,
                columnNumber: nil,
                raw: "`main.c`",
                fromBackticks: true
            )),
            .plain("，跑 "),
            .inlineCode("swift test"),
            .plain("，保留未闭合 `foo"),
        ])

        let shellCmd = InlineEntityParser.parse("跑 `git checkout -b feat/foo`")
        XCTAssertEqual(shellCmd, [
            .plain("跑 "),
            .inlineCode("git checkout -b feat/foo"),
        ])
    }

    func testMarkdownLinksWebAndLocalPaths() {
        let web = InlineEntityParser.parse("看 [标题](https://example.com/a/b) 和 [Swift](https://en.wikipedia.org/wiki/Swift_(programming_language))")
        XCTAssertEqual(web, [
            .plain("看 "),
            .webLink(ParsedWebLink(label: "标题", urlString: "https://example.com/a/b", raw: "[标题](https://example.com/a/b)", isCustomScheme: false)),
            .plain(" 和 "),
            .webLink(ParsedWebLink(label: "Swift", urlString: "https://en.wikipedia.org/wiki/Swift_(programming_language)", raw: "[Swift](https://en.wikipedia.org/wiki/Swift_(programming_language))", isCustomScheme: false)),
        ])

        let localAndURI = InlineEntityParser.parse("[doc](specs/SPEC.md) 和 [note](obsidian://open?vault=V&file=N)")
        XCTAssertEqual(localAndURI, [
            .filePath(ParsedFilePath(path: "specs/SPEC.md", alias: "doc", raw: "[doc](specs/SPEC.md)")),
            .plain(" 和 "),
            .webLink(ParsedWebLink(label: "note", urlString: "obsidian://open?vault=V&file=N", raw: "[note](obsidian://open?vault=V&file=N)", isCustomScheme: true)),
        ])
    }

    func testBareURLsAndURIs() {
        let cases = InlineEntityParser.parse("看https://example.com/path，(www.apple.com/macos). obsidian://open?vault=V&file=N file:///Users/a/b.md mailto:hi@example.com")
        XCTAssertEqual(cases, [
            .plain("看"),
            .webLink(ParsedWebLink(urlString: "https://example.com/path", raw: "https://example.com/path", isCustomScheme: false)),
            .plain("，("),
            .webLink(ParsedWebLink(urlString: "https://www.apple.com/macos", raw: "www.apple.com/macos", isCustomScheme: false)),
            .plain("). "),
            .webLink(ParsedWebLink(urlString: "obsidian://open?vault=V&file=N", raw: "obsidian://open?vault=V&file=N", isCustomScheme: true)),
            .plain(" "),
            .webLink(ParsedWebLink(urlString: "file:///Users/a/b.md", raw: "file:///Users/a/b.md", isCustomScheme: true)),
            .plain(" "),
            .webLink(ParsedWebLink(urlString: "mailto:hi@example.com", raw: "mailto:hi@example.com", isCustomScheme: true)),
        ])

        // Balanced parentheses inside bare URL stay intact
        let wiki = InlineEntityParser.parse("(https://en.wikipedia.org/wiki/Swift_(programming_language))")
        XCTAssertEqual(wiki, [
            .plain("("),
            .webLink(ParsedWebLink(urlString: "https://en.wikipedia.org/wiki/Swift_(programming_language)", raw: "https://en.wikipedia.org/wiki/Swift_(programming_language)", isCustomScheme: false)),
            .plain(")"),
        ])

        // Malformed URLs and numeric-only TLDs stay plain; real IPv4 URLs still match.
        XCTAssertEqual(InlineEntityParser.parse("https:// http://. mailto:bad http://v1.2"), [.plain("https:// http://. mailto:bad http://v1.2")])
        XCTAssertEqual(
            InlineEntityParser.parse("http://127.0.0.1:8080/api"),
            [.webLink(ParsedWebLink(urlString: "http://127.0.0.1:8080/api", raw: "http://127.0.0.1:8080/api", isCustomScheme: false))]
        )

        // copyableText strips backticks and Markdown link wrapper while preserving :line[:col].
        let backtickPath = ParsedFilePath(path: "~/Library/Application Support/NotchPad/config.json", lineNumber: 12, raw: "`~/Library/Application Support/NotchPad/config.json:12`", fromBackticks: true)
        XCTAssertEqual(backtickPath.copyableText, "~/Library/Application Support/NotchPad/config.json:12")
        let mdPath = ParsedFilePath(path: "specs/SPEC.md", alias: "doc", raw: "[doc](specs/SPEC.md)")
        XCTAssertEqual(mdPath.copyableText, "specs/SPEC.md")

        let menuSource = "[[W]] https://a.com/1 https://b.com/2 a.md b.md c.md d.md e.md f.md"
        let filteredNoWiki = InlineEntityParser.filterActionEntities(
            from: menuSource,
            allowWikiLinks: false,
            excludedURLStrings: ["https://a.com/1"],
            limit: 6
        )
        XCTAssertEqual(filteredNoWiki.count, 6)
        if case .webLink(let first) = filteredNoWiki[0] {
            XCTAssertEqual(first.urlString, "https://b.com/2")
        } else { XCTFail("Expected second webLink after exclusions") }
    }

    func testBareFilePaths() {
        let paths = [
            "~/claude/notchpad/build.sh",
            "/Users/demo/a/b.swift:12:4",
            "/tmp/snap",
            "./scripts/verify-loop.py",
            "../README.md",
            "Sources/NotchPad/Theme.swift:18",
            "Sources/NotchPad/",
        ]
        for p in paths {
            let parsed = InlineEntityParser.parse(p)
            guard parsed.count == 1, case .filePath = parsed[0] else {
                XCTFail("Expected single filePath for \(p), got \(parsed)")
                continue
            }
        }

        // CJK relative path after space matches; glued after CJK verb does not swallow verb
        let spaced = InlineEntityParser.parse("打开 日记/2026_12_23.md 完成")
        XCTAssertEqual(spaced, [
            .plain("打开 "),
            .filePath(ParsedFilePath(path: "日记/2026_12_23.md", raw: "日记/2026_12_23.md")),
            .plain(" 完成"),
        ])

        let cjkDir = InlineEntityParser.parse("整理 稿件/ 目录")
        XCTAssertEqual(cjkDir, [
            .plain("整理 "),
            .filePath(ParsedFilePath(path: "稿件/", isDirectory: true, raw: "稿件/")),
            .plain(" 目录"),
        ])

        let mixedPathAndProse = InlineEntityParser.parse("调整Sources/NotchPad/Theme.swift:18与SPEC.md")
        XCTAssertEqual(mixedPathAndProse, [
            .plain("调整"),
            .filePath(ParsedFilePath(path: "Sources/NotchPad/Theme.swift", lineNumber: 18, raw: "Sources/NotchPad/Theme.swift:18")),
            .plain("与"),
            .fileName(ParsedFileName(name: "SPEC.md", raw: "SPEC.md")),
        ])

        let mixedSegmentPath = InlineEntityParser.parse("查看 Sources/日记/2026_12_23.md 和 docs/审美基线.md 完成")
        XCTAssertEqual(mixedSegmentPath, [
            .plain("查看 "),
            .filePath(ParsedFilePath(path: "Sources/日记/2026_12_23.md", raw: "Sources/日记/2026_12_23.md")),
            .plain(" 和 "),
            .filePath(ParsedFilePath(path: "docs/审美基线.md", raw: "docs/审美基线.md")),
            .plain(" 完成"),
        ])
    }

    func testBareFileNames() {
        let input = "修改SPEC.md和config.json，检查 README.en.md、Theme.swift:42、2026_12_23.md、.gitignore、.env.local、Calendar.app，阅读 审美基线.md 文档"
        let segments = InlineEntityParser.parse(input)
        let files = segments.compactMap { seg -> String? in
            if case .fileName(let fn) = seg { return fn.displayText }
            return nil
        }
        XCTAssertEqual(files, [
            "SPEC.md",
            "config.json",
            "README.en.md",
            "Theme.swift:42",
            "2026_12_23.md",
            ".gitignore",
            ".env.local",
            "Calendar.app",
            "审美基线.md",
        ])
    }

    func testFalsePositiveGuardsStayPlain() {
        let plainSamples = [
            "/plan",
            "/swarm",
            "/outline",
            "/goal",
            "/compact",
            "A/B 测试",
            "CI/CD",
            "iOS/macOS",
            "PR/Issue",
            "12/25",
            "2026/12/28",
            "今天/明天",
            "置顶/优先",
            "12.31~1.1",
            "v1.9.0",
            "macOS 14.5",
            "3.14",
            "Theme.cyan",
            "AppModel.init",
            "model.config.tabs",
            "console.log(1)",
            "rgb.r",
            "entry.key",
            "github.com",
            "claude.ai",
            "swift.org",
            "main.c",
        ]
        for sample in plainSamples {
            let parsed = InlineEntityParser.parse(sample)
            XCTAssertEqual(parsed, [.plain(sample)], "Expected false-positive guard to stay plain for '\(sample)'")
        }
    }

    func testFormatterCompactionAndCandidates() {
        // Web link compaction
        let labeled = ParsedWebLink(label: "HIG", urlString: "https://developer.apple.com/design", raw: "[HIG](https://developer.apple.com/design)")
        XCTAssertEqual(InlineEntityFormatter.formatWebLink(labeled).displayText, "HIG")

        let prLink = ParsedWebLink(urlString: "https://github.com/MatsuriMW/notchpad/pull/26?tab=files&w=1&foo=bar", raw: "...")
        XCTAssertEqual(InlineEntityFormatter.formatWebLink(prLink, maxLength: 38).displayText, "github.com/MatsuriMW/notchpad/pull/26")

        let longLink = ParsedWebLink(urlString: "https://developer.apple.com/design/human-interface-guidelines/typography", raw: "...")
        let longDisplay = InlineEntityFormatter.formatWebLink(longLink, maxLength: 34).displayText
        XCTAssertTrue(longDisplay.hasPrefix("developer.apple.com/…/"), "Got \(longDisplay)")

        let mail = ParsedWebLink(urlString: "mailto:hi@example.com", raw: "mailto:hi@example.com", isCustomScheme: true)
        XCTAssertEqual(InlineEntityFormatter.formatWebLink(mail).displayText, "hi@example.com")

        let obs = ParsedWebLink(urlString: "obsidian://open?vault=Main&file=Notes%2FSPEC.md", raw: "...", isCustomScheme: true)
        XCTAssertEqual(InlineEntityFormatter.formatWebLink(obs).displayText, "obsidian › SPEC.md")

        let fileURL = ParsedWebLink(urlString: "file:///Users/demo/Library/Application%20Support/NotchPad/config.json", raw: "...", isCustomScheme: true)
        XCTAssertTrue(InlineEntityFormatter.formatWebLink(fileURL, maxLength: 38).displayText.contains("config.json"))

        // Path compaction
        let shortRel = InlineEntityFormatter.formatRawPath("docs/config.md")
        XCTAssertEqual(shortRel.directoryPrefix, "docs/")
        XCTAssertEqual(shortRel.fileName, "config.md")

        let deepHome = InlineEntityFormatter.formatRawPath("~/Library/Application Support/NotchPad/config.json", maxDirectoryLength: 24)
        XCTAssertEqual(deepHome.directoryPrefix, "~/…/NotchPad/")
        XCTAssertEqual(deepHome.fileName, "config.json")

        let deepAbs = InlineEntityFormatter.formatRawPath("/Users/demo/project/Sources/Theme.swift", lineSuffix: ":42", maxDirectoryLength: 24)
        XCTAssertEqual(deepAbs.directoryPrefix, "/…/Sources/")
        XCTAssertEqual(deepAbs.fileName, "Theme.swift")
        XCTAssertEqual(deepAbs.lineSuffix, ":42")

        let deepRelParent = InlineEntityFormatter.formatRawPath("Sources/NotchPad/Infrastructure/Theme.swift", lineSuffix: ":18", maxDirectoryLength: 24)
        XCTAssertEqual(deepRelParent.directoryPrefix, "…/Infrastructure/")
        XCTAssertEqual(deepRelParent.fileName, "Theme.swift")
        XCTAssertEqual(deepRelParent.lineSuffix, ":18")

        // Candidate path resolution order
        let homeCandidates = InlineEntityFormatter.candidateFilePaths(
            for: "~/a/b.md",
            contextFilePath: "/vault/日记/2026_12_23.md",
            vaultPath: "/vault",
            diaryFolder: "日记",
            homeDirectory: "/Users/test"
        )
        XCTAssertEqual(homeCandidates, ["/Users/test/a/b.md"])

        let relCandidates = InlineEntityFormatter.candidateFilePaths(
            for: "SPEC.md",
            contextFilePath: "/vault/日记/2026_12_23.md",
            vaultPath: "/vault",
            diaryFolder: "日记",
            homeDirectory: "/Users/test"
        )
        XCTAssertEqual(relCandidates, [
            "/vault/日记/SPEC.md",
            "/vault/SPEC.md",
        ])
    }

    func testExtractActionsDeduplicatesAndSkipsInlineCode() {
        let input = "跑 `swift test` 看 [[Note]] https://a.com/x SPEC.md [[Note]] https://a.com/x SPEC.md"
        let actions = InlineEntityParser.extractActions(from: input)
        XCTAssertEqual(actions.count, 3)
        if case .wikiLink(let w) = actions[0] {
            XCTAssertEqual(w.target, "Note")
        } else { XCTFail("Expected wikiLink first") }
        if case .webLink(let u) = actions[1] {
            XCTAssertEqual(u.urlString, "https://a.com/x")
        } else { XCTFail("Expected webLink second") }
        if case .fileName(let f) = actions[2] {
            XCTAssertEqual(f.name, "SPEC.md")
        } else { XCTFail("Expected fileName third") }
    }

    func testRealFilesystemCandidateResolution() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("notchpad-entity-fs-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        let diaryDir = root.appendingPathComponent("日记", isDirectory: true)
        let docsDir = root.appendingPathComponent("docs", isDirectory: true)
        let spacedDir = root.appendingPathComponent("Folder With Spaces", isDirectory: true)
        try fm.createDirectory(at: diaryDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: docsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: spacedDir, withIntermediateDirectories: true)

        let contextFile = diaryDir.appendingPathComponent("2026_12_28.md")
        let localDiaryNote = diaryDir.appendingPathComponent("local-note.md")
        let guideFile = docsDir.appendingPathComponent("guide.md")
        let rootIdeas = root.appendingPathComponent("Ideas.md")
        let diaryIdeas = diaryDir.appendingPathComponent("Ideas.md")
        let spacedConfig = spacedDir.appendingPathComponent("config.json")

        for url in [contextFile, localDiaryNote, guideFile, rootIdeas, diaryIdeas, spacedConfig] {
            try "test".write(to: url, atomically: true, encoding: .utf8)
        }

        let sample = "读 `Folder With Spaces/config.json`，参考 docs/guide.md、local-note.md、Ideas.md、../docs/guide.md 和 missing.swift"
        let actions = InlineEntityParser.extractActions(from: sample)

        func resolve(_ raw: String) -> String? {
            let candidates = InlineEntityFormatter.candidateFilePaths(
                for: raw,
                contextFilePath: contextFile.path,
                vaultPath: root.path,
                diaryFolder: "日记",
                homeDirectory: root.path
            )
            return candidates.first { fm.fileExists(atPath: $0) }
        }

        XCTAssertEqual(actions.count, 6)
        if case .filePath(let spaced) = actions[0] {
            XCTAssertEqual(resolve(spaced.path), spacedConfig.standardizedFileURL.path)
        } else { XCTFail("Expected spaced filePath") }
        if case .filePath(let guide) = actions[1] {
            XCTAssertEqual(resolve(guide.path), guideFile.standardizedFileURL.path)
        } else { XCTFail("Expected docs/guide.md filePath") }
        if case .fileName(let local) = actions[2] {
            XCTAssertEqual(resolve(local.name), localDiaryNote.standardizedFileURL.path)
        } else { XCTFail("Expected local-note.md fileName") }
        if case .fileName(let ideas) = actions[3] {
            // Context diary dir has priority over vault root when both contain the same filename.
            XCTAssertEqual(resolve(ideas.name), diaryIdeas.standardizedFileURL.path)
        } else { XCTFail("Expected Ideas.md fileName") }
        if case .filePath(let parentGuide) = actions[4] {
            XCTAssertEqual(resolve(parentGuide.path), guideFile.standardizedFileURL.path)
        } else { XCTFail("Expected ../docs/guide.md filePath") }
        if case .fileName(let missing) = actions[5] {
            XCTAssertNil(resolve(missing.name))
        } else { XCTFail("Expected missing.swift fileName") }
    }

    func testPreferredCreationPathAndFastPathConsistency() {
        XCTAssertEqual(
            InlineEntityFormatter.preferredCreationPath(
                for: "~/notes/new.md",
                contextFilePath: "/vault/日记/2026_12_29.md",
                vaultPath: "/vault",
                diaryFolder: "日记",
                homeDirectory: "/Users/test"
            ),
            "/Users/test/notes/new.md"
        )
        XCTAssertEqual(
            InlineEntityFormatter.preferredCreationPath(
                for: "missing.md",
                contextFilePath: "/vault/日记/2026_12_29.md",
                vaultPath: "/vault",
                diaryFolder: "日记",
                homeDirectory: "/Users/test"
            ),
            "/vault/日记/missing.md"
        )
        XCTAssertEqual(
            InlineEntityFormatter.preferredCreationPath(
                for: "Specs/design.md",
                contextFilePath: nil,
                vaultPath: "/vault",
                diaryFolder: "日记",
                homeDirectory: "/Users/test"
            ),
            "/vault/Specs/design.md"
        )
        // Relative path traversing within vault is allowed; escaping vault or home returns nil.
        XCTAssertEqual(
            InlineEntityFormatter.preferredCreationPath(
                for: "../docs/new.md",
                contextFilePath: "/vault/日记/2026_12_29.md",
                vaultPath: "/vault",
                diaryFolder: "日记",
                homeDirectory: "/Users/test"
            ),
            "/vault/docs/new.md"
        )
        XCTAssertNil(
            InlineEntityFormatter.preferredCreationPath(
                for: "../../outside.md",
                contextFilePath: "/vault/日记/2026_12_29.md",
                vaultPath: "/vault",
                diaryFolder: "日记",
                homeDirectory: "/Users/test"
            )
        )
        XCTAssertNil(
            InlineEntityFormatter.preferredCreationPath(
                for: "~/../escape.md",
                contextFilePath: "/vault/日记/2026_12_29.md",
                vaultPath: "/vault",
                diaryFolder: "日记",
                homeDirectory: "/Users/test"
            )
        )

        // Plain strings without any entity trigger bytes hit the fast path consistently.
        let plain = "纯文本待办 没有路径也没有链接"
        XCTAssertEqual(InlineEntityParser.parse(plain), [.plain(plain)])
        XCTAssertEqual(InlineEntityParser.parse(plain), [.plain(plain)])
    }
}
