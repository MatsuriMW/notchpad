import Foundation
import XCTest
@testable import NotchPadCore

final class PerformanceBenchmarkTests: XCTestCase {
    @discardableResult
    private static func measureMs(_ label: String, iterations: Int = 1, _ block: () -> Void) -> Double {
        // Warmup once for lazy statics.
        block()
        let start = CFAbsoluteTimeGetCurrent()
        for _ in 0..<iterations {
            block()
        }
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        print(String(format: "[BENCH] %-34s %8.3f ms (%d iter)", (label as NSString).utf8String!, elapsedMs, iterations))
        return elapsedMs
    }

    func testHorizonAggregationBenchmark() {
        let f = HorizonFixture()
        let events = (0..<500).map { i -> CalendarEvent in
            let start = Double((i % 365) * 24 + 8 + i % 10)
            return f.event("e\(i)", start, start + 2, allDay: i % 15 == 0)
        }
        let days = f.timelines(events, days: 365)
        var count = 0
        let ms = Self.measureMs("horizon_365d_500ev", iterations: 50) {
            count = HorizonStripBuilder.buildCalendar(days, calendar: f.calendar).bins.count
        }
        XCTAssertEqual(count, 365)
        XCTAssertLessThan(ms / 50, 1)
    }

    func testCoreHotPathBenchmarks() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let boundary = DayBoundary(hour: 7, minute: 0)
        let refDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12, minute: 0))!

        // 1. 7 days × ~50KB Obsidian diary parsing
        let diaryDoc = Self.makeSampleDiary(approxBytes: 50_000)
        let diaryDocs = (0..<7).map { i -> (path: String, day: Date, key: String, text: String) in
            let d = cal.date(byAdding: .day, value: -i, to: refDate)!
            return ("/vault/日记/2026_12_\(29 - i).md", d, "2026-12-\(29 - i)", diaryDoc)
        }
        var parsedCount = 0
        Self.measureMs("obsidian_parse_7x50KB", iterations: 3) {
            var total = 0
            for doc in diaryDocs {
                total += ObsidianTaskParser.parse(
                    text: doc.text,
                    filePath: doc.path,
                    day: doc.day,
                    dayKey: doc.key
                ).count
            }
            parsedCount = total
        }
        XCTAssertGreaterThan(parsedCount, 500)

        // 2. 500 items TodoSortKey computation + sorting (with DayBoundary 07:00)
        let rawTasks = (0..<500).map { i -> (isPinned: Bool, pinnedAt: Date?, priority: TaskPriority?, day: Date, timePrefix: String?, filePath: String, line: Int, id: String) in
            let dayOffset = -(i % 7)
            let day = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: refDate))!
            let prio: TaskPriority? = (i % 5 == 0) ? .a : ((i % 5 == 1) ? .b : ((i % 5 == 2) ? .c : nil))
            let tp: String? = (i % 2 == 0) ? String(format: "%02d:%02d", (8 + i) % 24, (i * 7) % 60) : nil
            return (i < 15, i < 15 ? refDate.addingTimeInterval(Double(-i * 60)) : nil, prio, day, tp, "/vault/日记/d\(i % 7).md", i, "id-\(i)")
        }
        var sortedCount = 0
        Self.measureMs("todo_sort_500_with_boundary", iterations: 5) {
            var dayStarts: [Date: Date] = [:]
            let keyed = rawTasks.map { item -> (String, TodoSortKey) in
                let intervalStart = dayStarts[item.day] ?? {
                    let s = boundary.interval(forLogicalDay: item.day, calendar: cal).start
                    dayStarts[item.day] = s
                    return s
                }()
                let ts = boundary.timestamp(forLogicalDay: item.day, timePrefix: item.timePrefix, intervalStart: intervalStart, calendar: cal)
                return (item.id, TodoSortKey(
                    isPinned: item.isPinned,
                    pinnedAt: item.pinnedAt,
                    priority: item.priority,
                    day: item.day,
                    timestamp: ts,
                    obsidianFilePath: item.filePath,
                    obsidianLineIndex: item.line,
                    stableID: item.id
                ))
            }
            let sorted = keyed.sorted { TodoOrdering.isBefore($0.1, $1.1) }
            sortedCount = sorted.count
        }
        XCTAssertEqual(sortedCount, 500)

        // 3. 500 task titles × 10 passes InlineEntityParser.parse (SwiftUI rerender simulation)
        let titles = (0..<500).map { i -> String in
            switch i % 4 {
            case 0: return "完成今日复盘并整理第 \(i) 条笔记内容"
            case 1: return "优化 [[刘海记]] 的 [[outline sidebar|Outline Sidebar]] 双链展示 #\(i)"
            case 2: return "检查 Sources/NotchPad/Infrastructure/Theme.swift:\(i) 和 SPEC.md 的改动"
            default: return "参考 https://github.com/MatsuriMW/notchpad/pull/\(i) 跟进合并"
            }
        }
        var segTotal = 0
        Self.measureMs("inline_entity_parse_500x10", iterations: 1) {
            var count = 0
            for _ in 0..<10 {
                for title in titles {
                    count += InlineEntityParser.parse(title).count
                }
            }
            segTotal = count
        }
        XCTAssertGreaterThan(segTotal, 5000)

        // 4. 200 GitHub PR/Issue JSON decoding (including ISO8601 dates)
        let ghData = Self.makeSampleGitHubJSON(repos: 10, prsPerRepo: 10, issuesPerRepo: 10)
        var ghCount = 0
        Self.measureMs("github_decode_200_items", iterations: 5) {
            if case .success(let page) = GitHubGraphQL.decodeAccountPage(ghData) {
                ghCount = page.items.count
            }
        }
        XCTAssertEqual(ghCount, 200)

        // 5. 90-day CalendarTimelineBuilder.build with 200 events
        let events = (0..<200).map { i -> CalendarEvent in
            let day = i % 90
            let hour = 8 + (i % 10)
            let start = cal.date(byAdding: .hour, value: day * 24 + hour, to: cal.startOfDay(for: refDate))!
            let end = start.addingTimeInterval(3600)
            return CalendarEvent(
                id: "ev-\(i)",
                eventIdentifier: "ev-\(i)",
                title: "Event \(i)",
                startDate: start,
                endDate: end,
                isAllDay: i % 15 == 0,
                calendarID: "cal-\(i % 3)",
                calendarTitle: "Cal \(i % 3)",
                calendarColorHex: "#5C86B4"
            )
        }
        var calDays = 0
        Self.measureMs("calendar_timeline_90d_200ev", iterations: 10) {
            calDays = CalendarTimelineBuilder.build(events: events, days: 90, now: refDate, calendar: cal).count
        }
        XCTAssertEqual(calDays, 90)

        // 6. SearchQuery.score over 500 ASCII & mixed task titles
        let query = SearchQuery("theme swift")
        let searchTargets = titles
        var hits = 0
        Self.measureMs("search_score_500_x10", iterations: 1) {
            var c = 0
            for _ in 0..<10 {
                for t in searchTargets {
                    if query.score(primary: t, secondary: ["Diary", "2026_12_29.md"]) != nil {
                        c += 1
                    }
                }
            }
            hits = c
        }
        XCTAssertGreaterThan(hits, 0)
    }

    func testExtendedHotPathBenchmarks() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let refDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12, minute: 0))!

        // 7. ~50KB tag-mode pipeline parsing
        var tagLines: [String] = ["## Backlog"]
        var tagBytes = 0
        var idx = 0
        while tagBytes < 50_000 {
            let line = (idx % 10 == 0)
                ? "## Section \(idx / 10)"
                : "- Idea \(idx) with [[Note \(idx % 5)]] #status/\(idx % 3 == 0 ? "draft" : (idx % 3 == 1 ? "review" : "done")) ^p-\(idx)"
            tagLines.append(line)
            tagBytes += line.utf8.count + 1
            idx += 1
        }
        let tagDoc = tagLines.joined(separator: "\n")
        let tagConfig = MarkdownPipelineConfig(
            mode: .tags,
            stages: [
                MarkdownPipelineStage(title: "Draft", tag: "draft"),
                MarkdownPipelineStage(title: "Review", tag: "review"),
            ],
            doneTitle: "Done"
        )
        var tagItems = 0
        Self.measureMs("tag_pipeline_parse_50KB", iterations: 3) {
            tagItems = TagPipelineParser.parseDocument(text: tagDoc, filePath: "/vault/ideas.md", config: tagConfig).items.count
        }
        XCTAssertGreaterThan(tagItems, 300)

        // 8. 200-line nested outline tree building
        let outlineLines = (0..<200).map { i -> String in
            let depth = i % 4
            return String(repeating: "\t", count: depth) + "- Block \(i) [[Ref \(i % 8)]] <!-- c:\(i) -->"
        }
        var rootCount = 0
        Self.measureMs("outline_tree_build_200lines", iterations: 10) {
            rootCount = OutlineTreeBuilder.buildTree(from: outlineLines).count
        }
        XCTAssertEqual(rootCount, 50)

        // 9. 500 tasks WikiLink grouping
        let groupTitles = (0..<500).map { i in
            i % 5 == 0 ? "Plain task \(i)" : "Work on [[Project \(i % 12)|Alias \(i)]] item \(i)"
        }
        var groupCount = 0
        Self.measureMs("wikilink_group_500", iterations: 5) {
            let grouped = TodoWikiLinkGrouping.group(
                Array(groupTitles.indices),
                rawTitle: { groupTitles[$0] },
                sortKey: { i in
                    TodoSortKey(isPinned: i < 5, priority: i % 3 == 0 ? .a : nil, day: refDate, timestamp: refDate, stableID: "\(i)")
                }
            )
            groupCount = grouped.count
        }
        XCTAssertEqual(groupCount, 13)

        // 10. 365 days legacyFoldDayKey
        let dates = (0..<365).map { cal.date(byAdding: .day, value: -$0, to: refDate)! }
        var keyCount = 0
        Self.measureMs("day_key_legacy_365d", iterations: 10) {
            var count = 0
            for d in dates {
                if !DayKeyPolicy.legacyFoldDayKey(d, calendar: cal).isEmpty { count += 1 }
            }
            keyCount = count
        }
        XCTAssertEqual(keyCount, 365)
    }

    private static func makeSampleDiary(approxBytes: Int) -> String {
        var lines = [
            "---",
            "journal: 每日",
            "journal-date: 2026-12-29",
            "---",
        ]
        var bytes = lines.joined(separator: "\n").utf8.count
        var i = 0
        while bytes < approxBytes {
            let line: String
            switch i % 8 {
            case 0:
                line = "- **09:30** TODO [#A] 优化 [[刘海记]] 性能与 [[outline sidebar|Outline Sidebar]] 双链 <!-- note --> ^blk-\(i)"
            case 1:
                line = "\t- 子项记录：检查 Sources/NotchPad/State/AppModel.swift:\(i)"
            case 2:
                line = "- DOING [#B] 跟进多平台发布脚本性能优化 #\(i)"
            case 3:
                line = "- [ ] 整理今天的灵感与阅读摘要 \(i)"
            case 4:
                line = "- DONE 完成第 \(i) 轮验证与文档检查 ^done-\(i)"
            case 5:
                line = "- **14:15** 🤖 Auto summary item \(i)"
            case 6:
                line = "\t- 第1轮：自动处理 <!-- ad-turn:abc:\(i) -->"
            default:
                line = "普通日记段落记录：今天下午思考了产品界面层次、响应速度与细节打磨方向 \(i)。"
            }
            lines.append(line)
            bytes += line.utf8.count + 1
            i += 1
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func makeSampleGitHubJSON(repos: Int, prsPerRepo: Int, issuesPerRepo: Int) -> Data {
        var repoNodes: [[String: Any]] = []
        for r in 0..<repos {
            var prs: [[String: Any]] = []
            for p in 0..<prsPerRepo {
                prs.append([
                    "number": p + 1,
                    "title": "PR \(r)-\(p): Improve speed",
                    "url": "https://github.com/org/repo\(r)/pull/\(p + 1)",
                    "isDraft": p % 4 == 0,
                    "reviewDecision": "APPROVED",
                    "mergeable": "MERGEABLE",
                    "createdAt": "2026-12-20T10:15:30.123Z",
                    "updatedAt": "2026-12-28T08:45:12Z",
                    "author": ["login": p % 3 == 0 ? "alice" : "me", "__typename": "User"],
                    "comments": ["totalCount": p],
                    "labels": ["nodes": [["name": "perf"]]],
                    "reviewRequests": ["nodes": []],
                    "commits": ["nodes": [["commit": ["statusCheckRollup": ["state": "SUCCESS"]]]]],
                ])
            }
            var issues: [[String: Any]] = []
            for k in 0..<issuesPerRepo {
                issues.append([
                    "number": 100 + k,
                    "title": "Issue \(r)-\(k)",
                    "url": "https://github.com/org/repo\(r)/issues/\(100 + k)",
                    "createdAt": "2026-12-21T03:00:00Z",
                    "updatedAt": "2026-12-27T18:20:05.500Z",
                    "author": ["login": "bob", "__typename": "User"],
                    "comments": ["totalCount": 1],
                    "labels": ["nodes": [["name": "bug"]]],
                ])
            }
            repoNodes.append([
                "nameWithOwner": "org/repo\(r)",
                "isFork": false,
                "pullRequests": ["nodes": prs],
                "closedPullRequests": ["nodes": []],
                "issues": ["nodes": issues],
            ])
        }
        let root: [String: Any] = [
            "data": [
                "viewer": [
                    "login": "me",
                    "repositories": [
                        "totalCount": repos,
                        "pageInfo": ["hasNextPage": false, "endCursor": NSNull()],
                        "nodes": repoNodes,
                    ],
                ],
            ],
        ]
        return try! JSONSerialization.data(withJSONObject: root)
    }
}
