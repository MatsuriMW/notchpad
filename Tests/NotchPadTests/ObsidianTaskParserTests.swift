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

        XCTAssertEqual(tasks.count, 8)
        XCTAssertEqual(tasks[0].keyword, "TODO")
        XCTAssertEqual(tasks[0].title, "洗澡")
        XCTAssertFalse(tasks[0].isDone)
        XCTAssertTrue(tasks[0].isInTodoLane())

        XCTAssertEqual(tasks[1].keyword, "TODO")
        XCTAssertEqual(tasks[1].title, "去录一个视频介绍 Outline Sidebar")
        XCTAssertFalse(tasks[1].isDone)

        // Agent Deck active DOING 🤖 record is tracked in Doing (excluded from Todo/Done)
        XCTAssertEqual(tasks[2].keyword, "DOING")
        XCTAssertTrue(tasks[2].isAgentRecord)
        XCTAssertEqual(tasks[2].title, "GitHub PR Check Across")
        XCTAssertEqual(tasks[2].timeRangeText, "20:15-20:45")
        XCTAssertEqual(tasks[2].effectiveTimePrefix, "20:45")
        XCTAssertTrue(tasks[2].isInDoingLane())
        XCTAssertFalse(tasks[2].isInTodoLane())
        XCTAssertEqual(tasks[2].childLineCount, 2)

        // Agent Deck DONE 🤖 record is tracked as isAgentRecord so Done lane filters it out
        XCTAssertEqual(tasks[3].keyword, "DONE")
        XCTAssertTrue(tasks[3].isAgentRecord)
        XCTAssertTrue(tasks[3].isDone)
        XCTAssertFalse(tasks[3].isInDoneLane)

        XCTAssertEqual(tasks[4].keyword, "TOREVIEW")
        XCTAssertFalse(tasks[4].isAgentRecord)
        XCTAssertEqual(tasks[4].title, "把 outline journal 内置对话做进来")
        XCTAssertEqual(tasks[4].timeRangeText, "05:57-07:55")
        XCTAssertTrue(tasks[4].isInTodoLane())
        XCTAssertFalse(tasks[4].isInDoingLane())

        XCTAssertTrue(tasks[5].isCheckbox)
        XCTAssertEqual(tasks[5].title, "买咖啡豆")
        XCTAssertFalse(tasks[5].isDone)

        XCTAssertTrue(tasks[6].isCheckbox)
        XCTAssertEqual(tasks[6].title, "回复邮件")
        XCTAssertTrue(tasks[6].isDone)
        XCTAssertTrue(tasks[6].isInDoneLane)

        XCTAssertEqual(tasks[7].keyword, "DONE")
        XCTAssertEqual(tasks[7].title, "整理 2026 年度项目总结")
        XCTAssertEqual(tasks[7].timeRangeText, "17:51-22:02")
        XCTAssertTrue(tasks[7].isDone)
        XCTAssertTrue(tasks[7].isInDoneLane)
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

    func testParsesAndSetsLogseqPrioritiesSafely() {
        let path = "/vault/日记/2026_12_23.md"
        let doc = """
        - TODO [#A] 紧急口播 ^blk-1
        - [ ] [#b] 买咖啡豆
        - **09:30** TOREVIEW [#C] 检查 PR <!-- comment -->
        - TODO 无优先级
        """
        let tasks = ObsidianTaskParser.parse(text: doc, filePath: path, day: sampleDay, dayKey: "2026-12-23")
        XCTAssertEqual(tasks.count, 4)
        XCTAssertEqual(tasks[0].priority, .a)
        XCTAssertEqual(tasks[0].title, "紧急口播")
        XCTAssertEqual(tasks[1].priority, .b)
        XCTAssertEqual(tasks[1].title, "买咖啡豆")
        XCTAssertEqual(tasks[2].priority, .c)
        XCTAssertEqual(tasks[2].title, "检查 PR")
        XCTAssertEqual(tasks[2].timePrefix, "09:30")
        XCTAssertNil(tasks[3].priority)

        // Add priority to plain task
        guard case .success(let added) = ObsidianTaskParser.setPriority(
            in: doc, lineIndex: 3, expectedRawLine: "- TODO 无优先级", priority: .a
        ) else { return XCTFail("Expected add priority success") }
        XCTAssertEqual(added.updatedLine, "- TODO [#A] 无优先级")

        // Change priority while preserving block ID
        guard case .success(let changed) = ObsidianTaskParser.setPriority(
            in: added.updatedText, lineIndex: 0, expectedRawLine: "- TODO [#A] 紧急口播 ^blk-1", priority: .c
        ) else { return XCTFail("Expected change priority success") }
        XCTAssertEqual(changed.updatedLine, "- TODO [#C] 紧急口播 ^blk-1")

        // Toggle DONE preserves priority token
        guard case .success(let toggled) = ObsidianTaskParser.toggleLine(
            in: changed.updatedText, lineIndex: 0, expectedRawLine: changed.updatedLine, toDone: true
        ) else { return XCTFail("Expected toggle with priority success") }
        XCTAssertEqual(toggled.updatedLine, "- DONE [#C] 紧急口播 ^blk-1")

        // Clear priority on checkbox line
        guard case .success(let cleared) = ObsidianTaskParser.setPriority(
            in: toggled.updatedText, lineIndex: 1, expectedRawLine: "- [ ] [#b] 买咖啡豆", priority: nil
        ) else { return XCTFail("Expected clear priority success") }
        XCTAssertEqual(cleared.updatedLine, "- [ ] 买咖啡豆")

        // Time prefix line keeps **09:30** and comment
        guard case .success(let timeChanged) = ObsidianTaskParser.setPriority(
            in: cleared.updatedText, lineIndex: 2, expectedRawLine: "- **09:30** TOREVIEW [#C] 检查 PR <!-- comment -->", priority: .a
        ) else { return XCTFail("Expected time prefix priority update success") }
        XCTAssertEqual(timeChanged.updatedLine, "- **09:30** TOREVIEW [#A] 检查 PR <!-- comment -->")

        // Stale or duplicate line returns .lineChanged
        let stale = ObsidianTaskParser.setPriority(in: doc, lineIndex: 3, expectedRawLine: "- TODO 已被改", priority: .b)
        guard case .failure(.lineChanged) = stale else { return XCTFail("Expected .lineChanged") }

        let dupDoc = "- TODO 重复\n- TODO 重复\n"
        let dup = ObsidianTaskParser.setPriority(in: dupDoc, lineIndex: 5, expectedRawLine: "- TODO 重复", priority: .a)
        guard case .failure(.lineChanged) = dup else { return XCTFail("Expected .lineChanged on duplicate") }

        // pinKey stays stable across priority update and line index shift
        let shifted = "\n" + changed.updatedText
        let reparsed = ObsidianTaskParser.parse(text: shifted, filePath: path, day: sampleDay, dayKey: "2026-12-23")
        XCTAssertEqual(reparsed[0].pinKey, tasks[0].pinKey)
        XCTAssertNotEqual(reparsed[0].lineIndex, tasks[0].lineIndex)
    }

    func testRawTitlePreservesWikiLinksWhileTitleAndPinKeyStayCompatible() {
        let path = "/vault/日记/2026_12_23.md"
        let doc = """
        - TODO 优化 [[刘海记]] 的 [[outline sidebar|Outline Sidebar]] 双链 <!-- note --> ^id-1
        \t- 子项 1
        \t- 子项 2
        - TODO 普通待办
        """
        let tasks = ObsidianTaskParser.parse(text: doc, filePath: path, day: sampleDay, dayKey: "2026-12-23")
        XCTAssertEqual(tasks.count, 2)
        XCTAssertEqual(tasks[0].title, "优化 刘海记 的 Outline Sidebar 双链")
        XCTAssertEqual(tasks[0].rawTitle, "优化 [[刘海记]] 的 [[outline sidebar|Outline Sidebar]] 双链")
        XCTAssertEqual(tasks[0].pinKey, "obs:\(path)|优化 刘海记 的 Outline Sidebar 双链")
        XCTAssertEqual(tasks[0].childLineCount, 2)
        XCTAssertEqual(tasks[1].childLineCount, 0)
    }

    func testUpdateTitlePreservesMetadataLineEndingsAndRejectsInvalid() {
        let lfDoc = "\t- **09:30** TOREVIEW [#B] 旧标题 [[笔记]] <!-- keep --> ^blk-9\n- [ ] 买咖啡\n"
        guard case .success(let updated) = ObsidianTaskParser.updateTitle(
            in: lfDoc,
            lineIndex: 0,
            expectedRawLine: "\t- **09:30** TOREVIEW [#B] 旧标题 [[笔记]] <!-- keep --> ^blk-9",
            newTitle: "新标题\n[[刘海记|NotchPad]]"
        ) else {
            return XCTFail("Expected updateTitle success")
        }
        XCTAssertEqual(updated.updatedLine, "\t- **09:30** TOREVIEW [#B] 新标题 [[刘海记|NotchPad]] <!-- keep --> ^blk-9")
        XCTAssertEqual(updated.rawTitle, "新标题 [[刘海记|NotchPad]]")
        XCTAssertEqual(updated.cleanTitle, "新标题 NotchPad")
        XCTAssertTrue(updated.updatedText.hasSuffix("\n- [ ] 买咖啡\n"))

        // CRLF preservation
        let crlfDoc = "- TODO 原文\r\n- TODO 其他\r\n"
        guard case .success(let crlfUpdated) = ObsidianTaskParser.updateTitle(
            in: crlfDoc,
            lineIndex: 0,
            expectedRawLine: "- TODO 原文",
            newTitle: "新原文"
        ) else {
            return XCTFail("Expected CRLF updateTitle success")
        }
        XCTAssertEqual(crlfUpdated.updatedText, "- TODO 新原文\r\n- TODO 其他\r\n")

        // Empty title rejected
        let empty = ObsidianTaskParser.updateTitle(in: lfDoc, lineIndex: 1, expectedRawLine: "- [ ] 买咖啡", newTitle: "  \n ")
        guard case .failure(.writeFailed) = empty else {
            return XCTFail("Expected empty title rejection, got \(empty)")
        }

        // Stale or duplicate line rejected
        let stale = ObsidianTaskParser.updateTitle(in: lfDoc, lineIndex: 1, expectedRawLine: "- [ ] 过期", newTitle: "改")
        guard case .failure(.lineChanged) = stale else {
            return XCTFail("Expected .lineChanged")
        }

        let dup = "- TODO 重复\n- TODO 重复\n"
        let dupRes = ObsidianTaskParser.updateTitle(in: dup, lineIndex: 4, expectedRawLine: "- TODO 重复", newTitle: "改")
        guard case .failure(.lineChanged) = dupRes else {
            return XCTFail("Expected .lineChanged on duplicate")
        }

        // Non-trailing inline HTML comment stays preserved in rawTitle and across updateTitle
        let inlineCommentDoc = "- TODO 整理方案 <!-- meta:v1 --> 补充细节 <!-- tail --> ^blk-2\n"
        let parsedInline = ObsidianTaskParser.parse(
            text: inlineCommentDoc,
            filePath: "/vault/日记/2026_12_23.md",
            day: sampleDay,
            dayKey: "2026-12-23"
        )
        XCTAssertEqual(parsedInline.count, 1)
        XCTAssertEqual(parsedInline[0].rawTitle, "整理方案 <!-- meta:v1 --> 补充细节")
        XCTAssertEqual(parsedInline[0].title, "整理方案  补充细节")
        guard case .success(let inlineUpdated) = ObsidianTaskParser.updateTitle(
            in: inlineCommentDoc,
            lineIndex: 0,
            expectedRawLine: parsedInline[0].rawLine,
            newTitle: parsedInline[0].rawTitle + "（已更新）"
        ) else {
            return XCTFail("Expected inline comment updateTitle success")
        }
        XCTAssertEqual(inlineUpdated.updatedLine, "- TODO 整理方案 <!-- meta:v1 --> 补充细节（已更新） <!-- tail --> ^blk-2")
    }

    func testDeleteLineWithAndWithoutChildren() {
        let doc = "- TODO 父任务\n\t- 子项1\n\t\t- 孙项\n\n- TODO 独立任务\n"
        // Default refuses deleting parent with children
        let blocked = ObsidianTaskParser.deleteLine(in: doc, lineIndex: 0, expectedRawLine: "- TODO 父任务", includeChildren: false)
        guard case .failure(.hasChildren(2)) = blocked else {
            return XCTFail("Expected .hasChildren(2), got \(blocked)")
        }

        // Explicit includeChildren deletes parent + contiguous child lines only
        guard case .success(let deletedTree) = ObsidianTaskParser.deleteLine(
            in: doc, lineIndex: 0, expectedRawLine: "- TODO 父任务", includeChildren: true
        ) else {
            return XCTFail("Expected delete with children success")
        }
        XCTAssertEqual(deletedTree.deletedLineCount, 3)
        XCTAssertEqual(deletedTree.updatedText, "\n- TODO 独立任务\n")

        // Single line deletion
        guard case .success(let single) = ObsidianTaskParser.deleteLine(
            in: deletedTree.updatedText, lineIndex: 1, expectedRawLine: "- TODO 独立任务"
        ) else {
            return XCTFail("Expected single line delete success")
        }
        XCTAssertEqual(single.deletedLineCount, 1)
        XCTAssertEqual(single.updatedText, "\n")

        // CRLF preservation
        let crlf = "- TODO A\r\n- TODO B\r\n"
        guard case .success(let crlfDel) = ObsidianTaskParser.deleteLine(in: crlf, lineIndex: 0, expectedRawLine: "- TODO A") else {
            return XCTFail("Expected CRLF delete success")
        }
        XCTAssertEqual(crlfDel.updatedText, "- TODO B\r\n")

        // Stale line
        let stale = ObsidianTaskParser.deleteLine(in: doc, lineIndex: 4, expectedRawLine: "- TODO 不存在")
        guard case .failure(.lineChanged) = stale else {
            return XCTFail("Expected .lineChanged")
        }
    }

    func testAppendTaskRespectsAgentDeckBoundaryAndEmptyFiles() {
        // Empty file
        guard case .success(let emptyRes) = ObsidianTaskParser.appendTask(to: "", title: "第一条", priority: .a) else {
            return XCTFail("Expected append to empty success")
        }
        XCTAssertEqual(emptyRes.insertedLine, "- TODO [#A] 第一条")
        XCTAssertEqual(emptyRes.insertedLineIndex, 0)
        XCTAssertEqual(emptyRes.updatedText, "- TODO [#A] 第一条\n")

        // File with Agent Deck managed section and blank line gap
        let withAD = """
        ---
        journal: 每日
        ---
        - TODO 已有任务

        <!-- agent-deck:layout:start -->
        ## 正在做
        <!-- agent-deck:layout:end -->
        """
        guard case .success(let adRes) = ObsidianTaskParser.appendTask(to: withAD, title: "新任务\n补充") else {
            return XCTFail("Expected append above Agent Deck success")
        }
        XCTAssertEqual(adRes.insertedLine, "- TODO 新任务 补充")
        XCTAssertEqual(adRes.insertedLineIndex, 4)
        XCTAssertEqual(adRes.updatedText, """
        ---
        journal: 每日
        ---
        - TODO 已有任务
        - TODO 新任务 补充

        <!-- agent-deck:layout:start -->
        ## 正在做
        <!-- agent-deck:layout:end -->
        """)

        // File where Agent Deck marker immediately follows frontmatter (no gap)
        let tightAD = "---\njournal: 每日\n---\n<!-- agent-deck:layout:start -->\n## 正在做\n"
        guard case .success(let tightRes) = ObsidianTaskParser.appendTask(to: tightAD, title: "首条") else {
            return XCTFail("Expected tight Agent Deck append success")
        }
        XCTAssertEqual(tightRes.updatedText, "---\njournal: 每日\n---\n- TODO 首条\n\n<!-- agent-deck:layout:start -->\n## 正在做\n")

        // File without Agent Deck marker appends at end
        let plain = "- TODO A\n- TODO B\n"
        guard case .success(let plainRes) = ObsidianTaskParser.appendTask(to: plain, title: "C", priority: .c) else {
            return XCTFail("Expected plain append success")
        }
        XCTAssertEqual(plainRes.insertedLineIndex, 2)
        XCTAssertEqual(plainRes.updatedText, "- TODO A\n- TODO B\n- TODO [#C] C\n")

        // Appending DONE record directly inserts `- DONE ...` above Agent Deck marker
        guard case .success(let doneRes) = ObsidianTaskParser.appendTask(to: withAD, title: "提前完成一项", keyword: "DONE") else {
            return XCTFail("Expected append DONE success")
        }
        XCTAssertEqual(doneRes.insertedLine, "- DONE 提前完成一项")
        XCTAssertEqual(doneRes.insertedLineIndex, 4)
        XCTAssertTrue(doneRes.updatedText.contains("- DONE 提前完成一项\n\n<!-- agent-deck:layout:start -->"))
    }

    func testDiaryPathsRespectCustomDayBoundary() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let ref = cal.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 0, minute: 48))!

        let midnightPaths = ObsidianTaskParser.diaryPaths(
            vaultPath: "/vault",
            diaryFolder: "日记",
            dateFormat: "YYYY_MM_DD",
            days: 1,
            referenceDate: ref,
            dayBoundary: .midnight,
            calendar: cal
        )
        XCTAssertEqual(midnightPaths.first?.dayKey, "2026-12-24")
        XCTAssertEqual(midnightPaths.first?.path, "/vault/日记/2026_12_24.md")

        let boundary7 = DayBoundary(hour: 7, minute: 0)
        let customPaths = ObsidianTaskParser.diaryPaths(
            vaultPath: "/vault",
            diaryFolder: "日记",
            dateFormat: "YYYY_MM_DD",
            days: 2,
            referenceDate: ref,
            dayBoundary: boundary7,
            calendar: cal
        )
        XCTAssertEqual(customPaths.map(\.dayKey), ["2026-12-23", "2026-12-22"])
        XCTAssertEqual(customPaths.first?.path, "/vault/日记/2026_12_23.md")
    }

    func testEffectiveTimePrefixCarryForwardIgnoresAIAndInvalidTimes() {
        let md = """
        ---
        journal: 每日
        ---
        - TODO 早于任何时间标记的任务
        - **10:15** 手动日记记录
        - TODO 继承十点十五分
        - **23:59** 🤖 AI 自动条目不得污染时间上下文
        \t- **23:58** 子行也不能污染
        - **22:00** 检查日志 <!-- ad-turn:abc:1 -->
        ```markdown
        - **21:00** 代码块里的时间不算
        ```
        - **25:99** 非法时间不得覆盖
        - [ ] 仍应继承十点十五分
        - **14:30** DONE 下午完成项
        - TODO 继承十四点三十分
        """
        let tasks = ObsidianTaskParser.parse(
            text: md,
            filePath: "/vault/日记/2026_12_23.md",
            day: sampleDay,
            dayKey: "2026-12-23"
        )
        XCTAssertEqual(tasks.count, 5)
        XCTAssertNil(tasks[0].timePrefix)
        XCTAssertNil(tasks[0].effectiveTimePrefix)

        XCTAssertNil(tasks[1].timePrefix)
        XCTAssertEqual(tasks[1].effectiveTimePrefix, "10:15")

        XCTAssertNil(tasks[2].timePrefix)
        XCTAssertEqual(tasks[2].effectiveTimePrefix, "10:15")

        XCTAssertEqual(tasks[3].timePrefix, "14:30")
        XCTAssertEqual(tasks[3].effectiveTimePrefix, "14:30")

        XCTAssertNil(tasks[4].timePrefix)
        XCTAssertEqual(tasks[4].effectiveTimePrefix, "14:30")
    }

    func testChildLinesDiaryOffsetMoveAndScaffold() {
        let source = """
        ---
        journal: 每日
        journal-date: 2026-12-25
        ---
        - TODO 父任务
        \t- 子项1
        \t\t- 孙项
        - TODO 保留项

        <!-- agent-deck:layout:start -->
        ## 正在做
        <!-- agent-deck:layout:end -->
        """
        let tasks = ObsidianTaskParser.parse(text: source, filePath: "/vault/日记/2026_12_25.md", day: sampleDay, dayKey: "2026-12-25")
        XCTAssertEqual(tasks[0].childLines, ["\t- 子项1", "\t\t- 孙项"])
        XCTAssertEqual(tasks[0].childLineCount, 2)

        // Scaffold tomorrow's diary frontmatter
        let scaffold = ObsidianTaskParser.scaffoldNewDiaryContent(fromSibling: source, targetDayKey: "2026-12-26")
        XCTAssertEqual(scaffold, "---\njournal: 每日\njournal-date: 2026-12-26\n---\n")

        // Move task block including children into tomorrow's diary
        guard case .success(let moved) = ObsidianTaskParser.moveTaskBlock(
            from: source,
            lineIndex: tasks[0].lineIndex,
            expectedRawLine: tasks[0].rawLine,
            into: scaffold
        ) else {
            return XCTFail("Expected moveTaskBlock success")
        }
        XCTAssertEqual(moved.movedLineCount, 3)
        XCTAssertFalse(moved.updatedSource.contains("父任务"))
        XCTAssertTrue(moved.updatedSource.contains("- TODO 保留项"))
        XCTAssertTrue(moved.updatedTarget.contains("journal-date: 2026-12-26\n---\n- TODO 父任务\n\t- 子项1\n\t\t- 孙项\n"))

        // diaryPath(dayOffset: 1) respects custom dayBoundary
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let ref = cal.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 2, minute: 0))!
        let tomorrow = ObsidianTaskParser.diaryPath(
            vaultPath: "/vault",
            diaryFolder: "日记",
            dateFormat: "YYYY_MM_DD",
            dayOffset: 1,
            referenceDate: ref,
            dayBoundary: DayBoundary(hour: 7),
            calendar: cal
        )
        XCTAssertEqual(tomorrow?.dayKey, "2026-12-26")
        XCTAssertEqual(tomorrow?.path, "/vault/日记/2026_12_26.md")
    }

    func testScaffoldPreservesCRLFAndMoveTaskBlockDedentsNestedSubtask() {
        let crlfSibling = "---\r\njournal: 每日\r\njournal-date: 2026-12-25\r\n---\r\n- TODO 昨天\r\n"
        let crlfScaffold = ObsidianTaskParser.scaffoldNewDiaryContent(fromSibling: crlfSibling, targetDayKey: "2026-12-26")
        XCTAssertEqual(crlfScaffold, "---\r\njournal: 每日\r\njournal-date: 2026-12-26\r\n---\r\n")

        // Moving a nested subtask into a diary ending with a 🤖 AI line must dedent root to 0
        // so it does not become hidden underneath the AI entry.
        let nestedSource = "- TODO 父任务\n\t- TODO 子任务\n\t\t- 孙行说明\n- TODO 保留项\n"
        let aiTarget = "- 🤖 自动记录\n"
        let parsed = ObsidianTaskParser.parse(text: nestedSource, filePath: "/v/2026_12_25.md", day: sampleDay, dayKey: "2026-12-25")
        XCTAssertEqual(parsed.map(\.title), ["父任务", "保留项"])
        let childNodes = OutlineTreeBuilder.buildTree(from: parsed[0].childLines)
        XCTAssertEqual(childNodes.count, 1)
        let subtask = childNodes[0]
        guard case .success(let moved) = ObsidianTaskParser.moveTaskBlock(
            from: nestedSource,
            lineIndex: parsed[0].lineIndex + 1 + subtask.lineOffset,
            expectedRawLine: subtask.rawLine,
            into: aiTarget
        ) else {
            return XCTFail("Expected nested moveTaskBlock success")
        }
        XCTAssertEqual(moved.movedLineCount, 2)
        XCTAssertEqual(moved.updatedSource, "- TODO 父任务\n- TODO 保留项\n")
        XCTAssertEqual(moved.updatedTarget, "- 🤖 自动记录\n- TODO 子任务\n\t- 孙行说明\n")
        let targetParsed = ObsidianTaskParser.parse(text: moved.updatedTarget, filePath: "/v/2026_12_26.md", day: sampleDay, dayKey: "2026-12-26")
        XCTAssertEqual(targetParsed.map(\.title), ["子任务"])
        XCTAssertEqual(targetParsed[0].childLines, ["\t- 孙行说明"])
    }

    func testSetKeywordAndActiveKeywordConfig() {
        let doc = "\t- **09:30** TODO [#A] 写方案 [[刘海记]] <!-- note --> ^blk-1\r\n- [ ] 买咖啡\r\n- TOREVIEW 审查 PR\r\n"

        guard case .success(let toDoing) = ObsidianTaskParser.setKeyword(
            in: doc,
            lineIndex: 0,
            expectedRawLine: "\t- **09:30** TODO [#A] 写方案 [[刘海记]] <!-- note --> ^blk-1",
            to: "doing"
        ) else {
            return XCTFail("Expected TODO -> DOING success")
        }
        XCTAssertEqual(toDoing.normalizedKeyword, "DOING")
        XCTAssertEqual(toDoing.updatedLine, "\t- **09:30** DOING [#A] 写方案 [[刘海记]] <!-- note --> ^blk-1")
        XCTAssertTrue(toDoing.updatedText.contains("\r\n"))

        guard case .success(let backToTodo) = ObsidianTaskParser.setKeyword(
            in: toDoing.updatedText,
            lineIndex: 0,
            expectedRawLine: toDoing.updatedLine,
            to: "TODO"
        ) else {
            return XCTFail("Expected DOING -> TODO success")
        }
        XCTAssertEqual(backToTodo.updatedText, doc)

        guard case .success(let boxToDoing) = ObsidianTaskParser.setKeyword(
            in: doc,
            lineIndex: 1,
            expectedRawLine: "- [ ] 买咖啡",
            to: "DOING"
        ) else {
            return XCTFail("Expected checkbox -> DOING success")
        }
        XCTAssertEqual(boxToDoing.updatedLine, "- DOING 买咖啡")

        guard case .success(let reviewToDoing) = ObsidianTaskParser.setKeyword(
            in: doc,
            lineIndex: 2,
            expectedRawLine: "- TOREVIEW 审查 PR",
            to: "DOING"
        ) else {
            return XCTFail("Expected TOREVIEW -> DOING success")
        }
        XCTAssertEqual(reviewToDoing.updatedLine, "- DOING 审查 PR")

        let invalid = ObsidianTaskParser.setKeyword(in: doc, lineIndex: 2, expectedRawLine: "- TOREVIEW 审查 PR", to: "   ")
        guard case .failure(.writeFailed) = invalid else {
            return XCTFail("Expected invalid keyword rejection")
        }

        let stale = ObsidianTaskParser.setKeyword(in: doc, lineIndex: 2, expectedRawLine: "- TOREVIEW 过期", to: "DOING")
        guard case .failure(.lineChanged) = stale else {
            return XCTFail("Expected .lineChanged")
        }

        let dup = "- TODO 重复\n- TODO 重复\n"
        let dupRes = ObsidianTaskParser.setKeyword(in: dup, lineIndex: 4, expectedRawLine: "- TODO 重复", to: "DOING")
        guard case .failure(.lineChanged) = dupRes else {
            return XCTFail("Expected .lineChanged on duplicate")
        }

        // Active keyword config merges Logseq additionalActiveKeywords and flags active tasks.
        let json = """
        { "additionalActiveKeywords": ["WORKING", "FOCUS"] }
        """.data(using: .utf8)!
        let kwConfig = ObsidianKeywordConfig.mergingLogseqData(json)
        XCTAssertTrue(kwConfig.activeSet.contains("DOING"))
        XCTAssertTrue(kwConfig.activeSet.contains("NOW"))
        XCTAssertTrue(kwConfig.activeSet.contains("IN-PROGRESS"))
        XCTAssertTrue(kwConfig.activeSet.contains("WORKING"))
        XCTAssertTrue(kwConfig.openSet.contains("WORKING"))

        let parsed = ObsidianTaskParser.parse(
            text: "- DOING 进行中\n- NOW 现在\n- IN-PROGRESS 推进中\n- WORKING 定制活跃词\n- TODO 待办\n- [ ] 复选框\n- DONE 完成\n",
            filePath: "/v/2026_12_29.md",
            day: sampleDay,
            dayKey: "2026-12-29",
            keywords: kwConfig
        )
        XCTAssertEqual(parsed.filter { $0.isActive(using: kwConfig) }.map(\.keyword), ["DOING", "NOW", "IN-PROGRESS", "WORKING"])
    }

    func testAgentDeckActiveRecordsAndDoingLaneSeparation() {
        let md = """
        - TODO 手动待办
        - DOING 手动进行中
        - PAUSE 手动暂停短词
        - PAUSED 02:49-04:09 手动暂停带时段
        - TOREVIEW 手动待审
        - DOING 🤖 10:15-10:42 **[[notchpad]] -> 实时追踪** ^agy-1
        \t- 第1轮：任务 <!-- ad-turn:1:1 -->
        - PAUSED 🤖 03:51-04:43 **[[notchpad]] -> 历史会话** ^agy-2
        - TOREVIEW 🤖 04:05-05:07 **[[nautilus-spiral-app]] -> PR #49** ^agy-3
        - NEEDOK 🤖 06:00-06:10 **等待确认** ^agy-4
        - DELEGATED 🤖 07:00-07:15 **已委派** ^agy-5
        - DONE 🤖 08:00-08:10 **已完成会话** ^agy-6
        - 🤖 无状态容器行
        """
        let tasks = ObsidianTaskParser.parse(text: md, filePath: "/v/2026_12_29.md", day: sampleDay, dayKey: "2026-12-29")
        let todoTitles = tasks.filter { $0.isInTodoLane() }.map(\.title)
        let doingItems = tasks.filter { $0.isInDoingLane() }
        let doneTitles = tasks.filter(\.isInDoneLane).map(\.title)

        XCTAssertEqual(todoTitles, ["手动待办", "手动待审"])
        XCTAssertEqual(doneTitles, [])
        XCTAssertEqual(doingItems.map(\.keyword), ["DOING", "PAUSE", "PAUSED", "DOING", "PAUSED", "TOREVIEW", "NEEDOK", "DELEGATED"])

        let agentDoing = doingItems.first { $0.isAgentRecord && $0.keyword == "DOING" }
        XCTAssertEqual(agentDoing?.title, "notchpad -> 实时追踪")
        XCTAssertEqual(agentDoing?.rawTitle, "[[notchpad]] -> 实时追踪")
        XCTAssertEqual(agentDoing?.timeRangeText, "10:15-10:42")
        XCTAssertEqual(agentDoing?.effectiveTimePrefix, "10:42")
        XCTAssertEqual(agentDoing?.childLineCount, 1)
        XCTAssertEqual(agentDoing?.doingSortRank(), 0)

        let pausedItem = doingItems.first { $0.keyword == "PAUSED" && !$0.isAgentRecord }
        XCTAssertEqual(pausedItem?.timeRangeText, "02:49-04:09")
        XCTAssertEqual(pausedItem?.doingSortRank(), 2)

        let reviewAgent = doingItems.first { $0.keyword == "TOREVIEW" && $0.isAgentRecord }
        XCTAssertEqual(reviewAgent?.doingSortRank(), 1)

        // Agent Deck records must never offer "move back to TODO" (would drop out of Todo/Doing/Done).
        for agentTask in tasks where agentTask.isAgentRecord {
            XCTAssertFalse(agentTask.canMoveToTodoLane(), "Agent record \(agentTask.keyword) should not move to TODO")
        }
        let manualDoing = doingItems.first { $0.keyword == "DOING" && !$0.isAgentRecord }
        let manualPaused = doingItems.first { $0.keyword == "PAUSED" && !$0.isAgentRecord }
        let manualTodo = tasks.first { $0.keyword == "TODO" && !$0.isAgentRecord }
        let agentDone = tasks.first { $0.keyword == "DONE" && $0.isAgentRecord }
        XCTAssertEqual(manualDoing?.canMoveToTodoLane(), true)
        XCTAssertEqual(manualPaused?.canMoveToTodoLane(), true)
        XCTAssertEqual(manualTodo?.canMoveToTodoLane(), false)
        XCTAssertEqual(agentDone?.canMoveToTodoLane(), false)

        // updateTitle preserves leading 🤖 and inline time range
        if let line = agentDoing?.rawLine {
            guard case .success(let edited) = ObsidianTaskParser.updateTitle(
                in: md,
                lineIndex: agentDoing!.lineIndex,
                expectedRawLine: line,
                newTitle: "[[notchpad]] -> 新标题"
            ) else {
                return XCTFail("Expected updateTitle to preserve agent prefix and time range")
            }
            XCTAssertEqual(edited.updatedLine, "- DOING 🤖 10:15-10:42 [[notchpad]] -> 新标题 ^agy-1")
        }
    }

    func testTrailingMetadataAndDisplayTitleFastPathEdgeCases() {
        XCTAssertEqual(MarkdownLinePrimitives.extractTrailingMetadata(from: "foo <!-- a <!-- b -->"), " <!-- a <!-- b -->")
        XCTAssertEqual(MarkdownLinePrimitives.extractTrailingMetadata(from: "task <!-- c1 --> <!-- c2 --> ^blk-9  "), " <!-- c1 --> <!-- c2 --> ^blk-9  ")
        XCTAssertEqual(MarkdownLinePrimitives.extractTrailingMetadata(from: "task^no-leading-space"), "")
        XCTAssertEqual(MarkdownLinePrimitives.extractTrailingMetadata(from: "plain task"), "")

        XCTAssertEqual(MarkdownLinePrimitives.cleanDisplayTitle(fromEditable: "[[a|b]]"), "b")
        XCTAssertEqual(MarkdownLinePrimitives.cleanDisplayTitle(fromEditable: "[[a|]]"), "a|")
        XCTAssertEqual(MarkdownLinePrimitives.cleanDisplayTitle(fromEditable: "[[plain]]"), "plain")
        XCTAssertEqual(MarkdownLinePrimitives.cleanDisplayTitle(fromEditable: "hi <!-- x --> and <!-- y --> [[z|Z]]"), "hi  and  Z")
        XCTAssertEqual(MarkdownLinePrimitives.cleanDisplayTitle(fromEditable: "unclosed <!-- comment [[link"), "unclosed <!-- comment [[link")
    }
}
