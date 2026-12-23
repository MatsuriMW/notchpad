import XCTest
@testable import NotchPadCore

final class ObsidianTaskParserTests: XCTestCase {
    private let sampleDay = Date(timeIntervalSince1970: 1_798_000_000)

    func testFiltersAIRecordsWhileKeepingHumanTasksAndBlockIDs() {
        let md = """
        ---
        journal: 每日
        journal-date: 2026-12-23
        ---
        - TODO 洗澡
        - todo 去录一个视频介绍 [[outline sidebar|Outline Sidebar]]
        ```markdown
        - TODO code block fake task
        ```
        <!-- agent-deck:layout:start -->
        ## 正在做
        - DOING 🤖 20:15-20:45 **GitHub PR Check Across** ^agy-pr-inbox-0romxslx6i
        \t- 第1轮：检查 PR <!-- ad-turn:0romxslx6i:1 -->
        \t\t- TODO nested child inside AI log should be skipped
        - DONE 🤖 19:00-19:30 **Auto summarized**
        ## 还要做
        - TOREVIEW 05:57-07:55 把 outline journal 内置对话做进来 ^agy-host-chat-2b67y4008u
        - [ ] 买咖啡豆
        - [x] 回复邮件
        - DONE 17:51-22:02 整理 2026 年度项目总结 ^mem-1234
        <!-- agent-deck:layout:end -->
        """

        let tasks = ObsidianTaskParser.parse(
            text: md,
            filePath: "/vault/日记/2026_12_23.md",
            day: sampleDay,
            dayKey: "2026-12-23"
        )

        XCTAssertEqual(tasks.count, 6)
        XCTAssertEqual(tasks[0].keyword, "TODO")
        XCTAssertEqual(tasks[0].title, "洗澡")
        XCTAssertFalse(tasks[0].isDone)

        XCTAssertEqual(tasks[1].keyword, "TODO")
        XCTAssertEqual(tasks[1].title, "去录一个视频介绍 Outline Sidebar")
        XCTAssertFalse(tasks[1].isDone)

        XCTAssertEqual(tasks[2].keyword, "TOREVIEW")
        XCTAssertEqual(tasks[2].title, "05:57-07:55 把 outline journal 内置对话做进来")
        XCTAssertFalse(tasks[2].isDone)

        XCTAssertTrue(tasks[3].isCheckbox)
        XCTAssertEqual(tasks[3].title, "买咖啡豆")
        XCTAssertFalse(tasks[3].isDone)

        XCTAssertTrue(tasks[4].isCheckbox)
        XCTAssertEqual(tasks[4].title, "回复邮件")
        XCTAssertTrue(tasks[4].isDone)

        XCTAssertEqual(tasks[5].keyword, "DONE")
        XCTAssertEqual(tasks[5].title, "17:51-22:02 整理 2026 年度项目总结")
        XCTAssertTrue(tasks[5].isDone)
    }

    func testToggleLineKeywordAndRestore() {
        let doc = "- TODO 洗澡\n- TOREVIEW 检查PR ^abc\n- [ ] 买奶\n"

        // TODO -> DONE
        let r1 = ObsidianTaskParser.toggleLine(in: doc, lineIndex: 0, expectedRawLine: "- TODO 洗澡", toDone: true)
        guard case .success(let s1) = r1 else { return XCTFail("Expected success") }
        XCTAssertEqual(s1.updatedLine, "- DONE 洗澡")
        XCTAssertTrue(s1.updatedText.hasPrefix("- DONE 洗澡\n"))

        // TOREVIEW -> DONE -> TOREVIEW (restore original keyword)
        let r2 = ObsidianTaskParser.toggleLine(in: s1.updatedText, lineIndex: 1, expectedRawLine: "- TOREVIEW 检查PR ^abc", toDone: true)
        guard case .success(let s2) = r2 else { return XCTFail("Expected success") }
        XCTAssertEqual(s2.updatedLine, "- DONE 检查PR ^abc")

        let r3 = ObsidianTaskParser.toggleLine(in: s2.updatedText, lineIndex: 1, expectedRawLine: "- DONE 检查PR ^abc", toDone: false, restoreKeyword: "TOREVIEW")
        guard case .success(let s3) = r3 else { return XCTFail("Expected success") }
        XCTAssertEqual(s3.updatedLine, "- TOREVIEW 检查PR ^abc")

        // Checkbox [ ] -> [x] -> [ ]
        let r4 = ObsidianTaskParser.toggleLine(in: doc, lineIndex: 2, expectedRawLine: "- [ ] 买奶", toDone: true)
        guard case .success(let s4) = r4 else { return XCTFail("Expected success") }
        XCTAssertEqual(s4.updatedLine, "- [x] 买奶")

        let r5 = ObsidianTaskParser.toggleLine(in: s4.updatedText, lineIndex: 2, expectedRawLine: "- [x] 买奶", toDone: false)
        guard case .success(let s5) = r5 else { return XCTFail("Expected success") }
        XCTAssertEqual(s5.updatedLine, "- [ ] 买奶")
    }

    func testToggleLineFallbackWhenShiftedAndFailsOnConflictOrDuplicate() {
        let shifted = "- 顶部新增\n- TODO 唯一条目\n"
        let ok = ObsidianTaskParser.toggleLine(in: shifted, lineIndex: 0, expectedRawLine: "- TODO 唯一条目", toDone: true)
        guard case .success(let res) = ok else { return XCTFail("Expected unique fallback match") }
        XCTAssertEqual(res.updatedText, "- 顶部新增\n- DONE 唯一条目\n")

        let changed = "- TODO 被改掉了\n"
        let bad = ObsidianTaskParser.toggleLine(in: changed, lineIndex: 0, expectedRawLine: "- TODO 原文", toDone: true)
        guard case .failure(.lineChanged) = bad else { return XCTFail("Expected .lineChanged, got \(bad)") }

        let duplicated = "- 顶部新增\n- TODO 重复\n- TODO 重复\n"
        let dup = ObsidianTaskParser.toggleLine(in: duplicated, lineIndex: 0, expectedRawLine: "- TODO 重复", toDone: true)
        guard case .failure(.lineChanged) = dup else { return XCTFail("Expected .lineChanged, got \(dup)") }
    }

    func testMergingLogseqDataExcludesYesAndNo() {
        let json = """
        {
          "additionalInactiveKeywords": ["CUSTOMOPEN"],
          "additionalCompletedKeywords": ["YES", "NO", "CUSTOMDONE"]
        }
        """.data(using: .utf8)!
        let cfg = ObsidianKeywordConfig.mergingLogseqData(json)
        XCTAssertTrue(cfg.openSet.contains("CUSTOMOPEN"))
        XCTAssertTrue(cfg.doneSet.contains("CUSTOMDONE"))
        XCTAssertFalse(cfg.doneSet.contains("YES"))
        XCTAssertFalse(cfg.doneSet.contains("NO"))
    }

    func testTaskIDStaysStableAcrossToggleAndReparse() {
        let path = "/vault/日记/2026_12_23.md"
        let openDoc = "- TODO 洗澡\n- [ ] 买咖啡\n"
        let parsedOpen = ObsidianTaskParser.parse(text: openDoc, filePath: path, day: sampleDay, dayKey: "2026-12-23")
        XCTAssertEqual(parsedOpen.count, 2)
        XCTAssertEqual(parsedOpen[0].id, "\(path):0")
        XCTAssertEqual(parsedOpen[1].id, "\(path):1")

        guard case .success(let t1) = ObsidianTaskParser.toggleLine(
            in: openDoc, lineIndex: parsedOpen[0].lineIndex, expectedRawLine: parsedOpen[0].rawLine, toDone: true
        ),
        case .success(let t2) = ObsidianTaskParser.toggleLine(
            in: t1.updatedText, lineIndex: parsedOpen[1].lineIndex, expectedRawLine: parsedOpen[1].rawLine, toDone: true
        ) else {
            return XCTFail("Expected toggle to succeed")
        }

        let parsedDone = ObsidianTaskParser.parse(text: t2.updatedText, filePath: path, day: sampleDay, dayKey: "2026-12-23")
        XCTAssertEqual(parsedDone.count, 2)
        XCTAssertEqual(parsedDone[0].id, parsedOpen[0].id)
        XCTAssertEqual(parsedDone[1].id, parsedOpen[1].id)
        XCTAssertTrue(parsedDone[0].isDone)
        XCTAssertTrue(parsedDone[1].isDone)
    }
}
