import Foundation
import XCTest
@testable import NotchPadCore

final class CoreParsersAndPolicyFuzzTests: XCTestCase {
    private static let defaultSeed: UInt64 = 0x4E50_4655_5A5A_0001 // 5643087665497243649
    private static let defaultIterations = 150

    private var fuzzSeed: UInt64 {
        guard let raw = ProcessInfo.processInfo.environment["FUZZ_SEED"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let parsed = UInt64(raw)
        else { return Self.defaultSeed }
        return parsed
    }

    private var fuzzIterations: Int {
        guard let raw = ProcessInfo.processInfo.environment["FUZZ_ITERS"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let parsed = Int(raw),
              parsed > 0
        else { return Self.defaultIterations }
        return parsed
    }

    // MARK: - SplitMix64 PRNG

    private struct SplitMix64 {
        private var state: UInt64

        init(seed: UInt64) {
            self.state = seed
        }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func nextBool(trueProbabilityPercent: Int = 50) -> Bool {
            nextInt(in: 0...99) < trueProbabilityPercent
        }

        mutating func nextInt(in range: ClosedRange<Int>) -> Int {
            let lower = Int64(range.lowerBound)
            let upper = Int64(range.upperBound)
            let span = UInt64(bitPattern: upper &- lower) &+ 1
            if span == 0 {
                return Int(truncatingIfNeeded: next())
            }
            let offset = next() % span
            return Int(Int64(bitPattern: UInt64(bitPattern: lower) &+ offset))
        }

        mutating func pick<T>(_ items: [T]) -> T {
            items[nextInt(in: 0...(items.count - 1))]
        }
    }

    func testHorizonHitTestingAndBusyUnionFuzz() {
        var rng = SplitMix64(seed: fuzzSeed)
        let f = HorizonFixture()
        for _ in 0..<fuzzIterations {
            let count = rng.nextInt(in: 1...365)
            let layout = HorizonStripLayout(width: Double(rng.nextInt(in: 320...1200)), count: count)
            let index = rng.nextInt(in: 0...(count - 1))
            XCTAssertEqual(layout.binIndex(at: Double(index) * layout.stride + layout.binWidth / 2), index)
            var hours = Set<Int>()
            let events = (0..<15).map { i -> CalendarEvent in
                let start = rng.nextInt(in: 0...23)
                let end = rng.nextInt(in: (start + 1)...24)
                hours.formUnion(start..<end)
                return f.event("e\(i)", Double(start), Double(end))
            }
            let strip = HorizonStripBuilder.buildCalendar(f.timelines(events, days: 1), calendar: f.calendar)
            XCTAssertEqual(strip.bins.first?.busyMinutes, hours.count * 60)
            XCTAssertLessThanOrEqual(strip.bins[0].heightRatio, 1)
        }
    }

    // MARK: - ObsidianTaskParser

    func testObsidianTaskParserFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed)
        let refDay = Date(timeIntervalSince1970: 1_798_000_000)

        for iter in 0..<iters {
            let doc = randomObsidianMarkdown(rng: &rng)
            let expectedSep = doc.contains("\r\n") ? "\r\n" : "\n"
            let split = MarkdownLinePrimitives.splitLines(doc)
            let tasks = ObsidianTaskParser.parse(
                text: doc,
                filePath: "/vault/日记/fuzz.md",
                day: refDay,
                dayKey: "2026-12-24"
            )

            // Parse must be deterministic.
            let secondPass = ObsidianTaskParser.parse(
                text: doc,
                filePath: "/vault/日记/fuzz.md",
                day: refDay,
                dayKey: "2026-12-24"
            )
            XCTAssertEqual(tasks, secondPass, "Non-deterministic parse seed=\(seed) iter=\(iter)")

            for task in tasks {
                XCTAssertTrue(
                    split.lines.indices.contains(task.lineIndex),
                    "Out-of-bounds lineIndex \(task.lineIndex) in \(split.lines.count) lines seed=\(seed) iter=\(iter)"
                )
                XCTAssertEqual(
                    split.lines[task.lineIndex],
                    task.rawLine,
                    "rawLine mismatch seed=\(seed) iter=\(iter)"
                )
                XCTAssertFalse(task.title.isEmpty, "Empty parsed title seed=\(seed) iter=\(iter)")
                if task.isAgentRecord {
                    XCTAssertFalse(task.isInTodoLane(), "Agent task leaked into Todo lane seed=\(seed) iter=\(iter)")
                    XCTAssertFalse(task.isInDoneLane, "Agent task leaked into Done lane seed=\(seed) iter=\(iter)")
                } else {
                    XCTAssertFalse(task.rawTitle.hasPrefix("🤖"), "Unmarked AI task leaked seed=\(seed) iter=\(iter)")
                }
                XCTAssertFalse(task.rawLine.contains("<!-- ad-turn:"), "ad-turn log leaked seed=\(seed) iter=\(iter)")
                XCTAssertGreaterThanOrEqual(task.childLineCount, 0, "Negative childLineCount seed=\(seed) iter=\(iter)")
                XCTAssertLessThan(
                    task.lineIndex + task.childLineCount,
                    split.lines.count,
                    "childLineCount exceeds doc bounds seed=\(seed) iter=\(iter)"
                )
            }

            // Round-trip stability on toggle for a parsed task.
            if let task = tasks.first {
                let targetDone = !task.isDone
                let restoreKw = task.isCheckbox ? "TODO" : (task.isDone ? "TODO" : task.keyword)
                let toggleResult = ObsidianTaskParser.toggleLine(
                    in: doc,
                    lineIndex: task.lineIndex,
                    expectedRawLine: task.rawLine,
                    toDone: targetDone,
                    restoreKeyword: restoreKw
                )
                if case .success(let firstToggle) = toggleResult {
                    if !doc.isEmpty && doc.contains(expectedSep) {
                        XCTAssertTrue(
                            firstToggle.updatedText.contains(expectedSep),
                            "Line ending separator lost after toggle seed=\(seed) iter=\(iter)"
                        )
                    }
                    if expectedSep == "\n" {
                        XCTAssertFalse(
                            firstToggle.updatedText.contains("\r\n"),
                            "Unexpected CRLF introduced after toggle seed=\(seed) iter=\(iter)"
                        )
                    }
                    if doc.hasSuffix(expectedSep) {
                        XCTAssertTrue(
                            firstToggle.updatedText.hasSuffix(expectedSep),
                            "Trailing newline lost after toggle seed=\(seed) iter=\(iter)"
                        )
                    } else if !doc.isEmpty {
                        XCTAssertFalse(
                            firstToggle.updatedText.hasSuffix(expectedSep),
                            "Unexpected trailing newline added after toggle seed=\(seed) iter=\(iter)"
                        )
                    }

                    // Toggling back restores the original document text (unless the original used [X] normalized to [x]).
                    let backToggle = ObsidianTaskParser.toggleLine(
                        in: firstToggle.updatedText,
                        lineIndex: task.lineIndex,
                        expectedRawLine: firstToggle.updatedLine,
                        toDone: task.isDone,
                        restoreKeyword: restoreKw
                    )
                    guard case .success(let restored) = backToggle else {
                        XCTFail("Toggle round-trip back failed: \(backToggle) seed=\(seed) iter=\(iter)")
                        continue
                    }
                    let normalizedOriginal = doc.replacingOccurrences(of: "[X]", with: "[x]")
                    let normalizedRestored = restored.updatedText.replacingOccurrences(of: "[X]", with: "[x]")
                    let reparsed = ObsidianTaskParser.parse(
                        text: restored.updatedText,
                        filePath: "/vault/日记/fuzz.md",
                        day: refDay,
                        dayKey: "2026-12-24"
                    )
                    XCTAssertEqual(
                        reparsed.first(where: { $0.lineIndex == task.lineIndex })?.isDone,
                        task.isDone,
                        "Toggle round-trip changed isDone seed=\(seed) iter=\(iter)"
                    )
                    if task.isCheckbox {
                        XCTAssertEqual(
                            normalizedRestored,
                            normalizedOriginal,
                            "Checkbox toggle round-trip mismatch seed=\(seed) iter=\(iter)"
                        )
                    }
                } else {
                    XCTFail("toggleLine failed for parsed task \(task.rawLine) seed=\(seed) iter=\(iter) result=\(toggleResult)")
                }
            }

            // Append invariant: non-empty title appends cleanly and preserves line ending style.
            let appendTitle = rng.pick(["新任务", "Review [[Note|Alias]]", "Ship 🚀 item", "  trim  me  ", "multi\nline\ntask"])
            let appendResult = ObsidianTaskParser.appendTask(
                to: doc,
                title: appendTitle,
                priority: rng.pick([nil, .a, .b, .c]),
                keyword: rng.pick(["TODO", "todo", "TOREVIEW", "  "])
            )
            guard case .success(let appended) = appendResult else {
                XCTFail("appendTask failed seed=\(seed) iter=\(iter) result=\(appendResult)")
                continue
            }
            let appendedSplit = MarkdownLinePrimitives.splitLines(appended.updatedText)
            XCTAssertTrue(
                appendedSplit.lines.indices.contains(appended.insertedLineIndex),
                "insertedLineIndex out of bounds seed=\(seed) iter=\(iter)"
            )
            XCTAssertEqual(
                appendedSplit.lines[appended.insertedLineIndex],
                appended.insertedLine,
                "insertedLine mismatch seed=\(seed) iter=\(iter)"
            )
            if !doc.isEmpty && expectedSep == "\n" {
                XCTAssertFalse(
                    appended.updatedText.contains("\r\n"),
                    "appendTask introduced CRLF in LF doc seed=\(seed) iter=\(iter)"
                )
            }
            if doc.hasSuffix(expectedSep) {
                XCTAssertTrue(
                    appended.updatedText.hasSuffix(expectedSep),
                    "appendTask dropped trailing newline seed=\(seed) iter=\(iter)"
                )
            }
        }
    }

    // MARK: - WikiLinkParser

    func testWikiLinkParserFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed)

        for iter in 0..<iters {
            let input = randomWikiLinkText(rng: &rng)
            let segments = WikiLinkParser.parse(input)

            // Lossless segmentation: concatenating raw chunks must equal the original string.
            let reconstructed = segments.map { segment -> String in
                switch segment {
                case .plain(let s): return s
                case .wikiLink(let link): return link.raw
                }
            }.joined()
            XCTAssertEqual(reconstructed, input, "WikiLink segmentation lost text seed=\(seed) iter=\(iter)")

            // Deterministic parse and no adjacent plain segments.
            XCTAssertEqual(segments, WikiLinkParser.parse(input), "Non-deterministic WikiLink parse seed=\(seed) iter=\(iter)")
            if segments.count > 1 {
                for idx in 1..<segments.count {
                    if case .plain = segments[idx - 1], case .plain = segments[idx] {
                        XCTFail("Adjacent plain segments were not coalesced seed=\(seed) iter=\(iter)")
                    }
                }
            }

            let extracted = WikiLinkParser.extractLinks(from: input)
            var seenKeys = Set<String>()
            for link in extracted {
                XCTAssertTrue(link.raw.hasPrefix("[["), "Invalid link prefix \(link.raw) seed=\(seed) iter=\(iter)")
                XCTAssertTrue(link.raw.hasSuffix("]]"), "Invalid link suffix \(link.raw) seed=\(seed) iter=\(iter)")
                XCTAssertFalse(
                    link.raw.unicodeScalars.contains(where: { $0 == "\n" || $0 == "\r" }),
                    "Link contains newline \(link.raw) seed=\(seed) iter=\(iter)"
                )
                XCTAssertTrue(input.contains(link.raw), "Extracted link missing from input seed=\(seed) iter=\(iter)")
                XCTAssertTrue(
                    !link.target.isEmpty || link.heading != nil,
                    "Extracted link has empty target and nil heading seed=\(seed) iter=\(iter)"
                )
                XCTAssertFalse(link.displayText.isEmpty, "Empty displayText seed=\(seed) iter=\(iter)")
                let key = "\(link.target)\0\(link.heading ?? "")\0\(link.alias ?? "")"
                XCTAssertTrue(seenKeys.insert(key).inserted, "Duplicate extracted link seed=\(seed) iter=\(iter)")
            }
        }
    }

    // MARK: - MarkdownPipelineParser

    func testMarkdownPipelineParserFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed)

        for iter in 0..<iters {
            let stageCount = rng.nextInt(in: 0...4)
            let stages = (0..<stageCount).map { idx in
                MarkdownPipelineStage(
                    title: rng.pick(["Ideas", "Stage \(idx)", "待拍", "Editing \(idx)"]),
                    aliases: rng.nextBool() ? ["Alias \(idx)", "别名\(idx)"] : []
                )
            }
            let doneTitle = rng.pick(["Done", "Filmed", "已完成", ""])
            let doc = randomPipelineMarkdown(stages: stages, doneTitle: doneTitle, rng: &rng)
            let filePath = "/tmp/pipeline-\(iter).md"

            let items = MarkdownPipelineParser.parse(text: doc, filePath: filePath, stages: stages, doneTitle: doneTitle)
            validatePipelineItems(items, doc: doc, filePath: filePath, stages: stages, seed: seed, iter: iter, op: "initial")

            // Append into a valid stage (when stages exist).
            var currentDoc = doc
            if !stages.isEmpty {
                let targetStage = rng.nextInt(in: 0...(stages.count - 1))
                let appended = MarkdownPipelineParser.appendItem(
                    to: currentDoc,
                    title: rng.pick(["New video", "选题 [[测试]]", "Clip 🎬", "multi\nline"]),
                    stageIndex: targetStage,
                    stages: stages,
                    doneTitle: doneTitle
                )
                guard case .success(let updated) = appended else {
                    XCTFail("Pipeline appendItem failed seed=\(seed) iter=\(iter) result=\(appended)")
                    continue
                }
                currentDoc = updated
                let afterAppend = MarkdownPipelineParser.parse(text: currentDoc, filePath: filePath, stages: stages, doneTitle: doneTitle)
                validatePipelineItems(afterAppend, doc: currentDoc, filePath: filePath, stages: stages, seed: seed, iter: iter, op: "append")
            }

            // Update title on a parsed item.
            let itemsBeforeEdit = MarkdownPipelineParser.parse(text: currentDoc, filePath: filePath, stages: stages, doneTitle: doneTitle)
            if let item = itemsBeforeEdit.first {
                let edited = MarkdownPipelineParser.updateTitle(
                    in: currentDoc,
                    lineIndex: item.lineIndex,
                    expectedRawLine: item.rawLine,
                    newTitle: rng.pick(["Updated item", "改写标题 🚀", "Title with [[Link]]"])
                )
                if case .success(let updated) = edited {
                    currentDoc = updated
                    let afterEdit = MarkdownPipelineParser.parse(text: currentDoc, filePath: filePath, stages: stages, doneTitle: doneTitle)
                    validatePipelineItems(afterEdit, doc: currentDoc, filePath: filePath, stages: stages, seed: seed, iter: iter, op: "updateTitle")
                } else {
                    XCTFail("Pipeline updateTitle failed for parsed item seed=\(seed) iter=\(iter) result=\(edited)")
                }
            }

            // Move a parsed item to another stage or done.
            let itemsBeforeMove = MarkdownPipelineParser.parse(text: currentDoc, filePath: filePath, stages: stages, doneTitle: doneTitle)
            if let item = itemsBeforeMove.last {
                let toDone = stages.isEmpty ? true : rng.nextBool(trueProbabilityPercent: 35)
                let destStage: Int? = toDone ? nil : rng.nextInt(in: 0...(stages.count - 1))
                let moved = MarkdownPipelineParser.moveItem(
                    in: currentDoc,
                    lineIndex: item.lineIndex,
                    expectedRawLine: item.rawLine,
                    toStageIndex: destStage,
                    toDone: toDone,
                    stages: stages,
                    doneTitle: doneTitle
                )
                if case .success(let updated) = moved {
                    currentDoc = updated
                    let afterMove = MarkdownPipelineParser.parse(text: currentDoc, filePath: filePath, stages: stages, doneTitle: doneTitle)
                    validatePipelineItems(afterMove, doc: currentDoc, filePath: filePath, stages: stages, seed: seed, iter: iter, op: "moveItem")
                } else {
                    XCTFail("Pipeline moveItem failed for parsed item seed=\(seed) iter=\(iter) result=\(moved)")
                }
            }

            // Delete a parsed item.
            let itemsBeforeDelete = MarkdownPipelineParser.parse(text: currentDoc, filePath: filePath, stages: stages, doneTitle: doneTitle)
            if let item = itemsBeforeDelete.first {
                let deleted = MarkdownPipelineParser.deleteItem(
                    in: currentDoc,
                    lineIndex: item.lineIndex,
                    expectedRawLine: item.rawLine
                )
                if case .success(let updated) = deleted {
                    let afterDelete = MarkdownPipelineParser.parse(text: updated, filePath: filePath, stages: stages, doneTitle: doneTitle)
                    validatePipelineItems(afterDelete, doc: updated, filePath: filePath, stages: stages, seed: seed, iter: iter, op: "deleteItem")
                } else {
                    XCTFail("Pipeline deleteItem failed for parsed item seed=\(seed) iter=\(iter) result=\(deleted)")
                }
            }
        }
    }

    private func validatePipelineItems(
        _ items: [MarkdownPipelineItem],
        doc: String,
        filePath: String,
        stages: [MarkdownPipelineStage],
        seed: UInt64,
        iter: Int,
        op: String
    ) {
        let split = MarkdownLinePrimitives.splitLines(doc)
        for item in items {
            XCTAssertTrue(
                split.lines.indices.contains(item.lineIndex),
                "Pipeline \(op) lineIndex out of bounds seed=\(seed) iter=\(iter)"
            )
            XCTAssertEqual(
                split.lines[item.lineIndex],
                item.rawLine,
                "Pipeline \(op) rawLine mismatch seed=\(seed) iter=\(iter)"
            )
            XCTAssertEqual(
                item.id,
                "\(filePath):\(item.lineIndex)",
                "Pipeline \(op) id mismatch seed=\(seed) iter=\(iter)"
            )
            XCTAssertFalse(item.title.isEmpty, "Pipeline \(op) empty title seed=\(seed) iter=\(iter)")
            XCTAssertGreaterThanOrEqual(item.childLineCount, 0, "Pipeline \(op) negative childLineCount seed=\(seed) iter=\(iter)")
            XCTAssertLessThan(
                item.lineIndex + item.childLineCount,
                split.lines.count,
                "Pipeline \(op) childLineCount out of bounds seed=\(seed) iter=\(iter)"
            )
            if item.isDone {
                XCTAssertNil(item.stageIndex, "Pipeline \(op) done item has stageIndex seed=\(seed) iter=\(iter)")
            } else if let idx = item.stageIndex {
                XCTAssertTrue(
                    stages.indices.contains(idx),
                    "Pipeline \(op) invalid stageIndex \(idx) seed=\(seed) iter=\(iter)"
                )
            }
        }
    }

    // MARK: - PinnedMarkdownParser

    func testPinnedMarkdownParserFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed)

        for iter in 0..<iters {
            let heading = rng.pick(["This Month", "本月目标", "Pinned", "Goals"])
            let doc = randomPinnedMarkdown(heading: heading, rng: &rng)

            let first = PinnedMarkdownParser.parse(doc, heading: heading)
            let second = PinnedMarkdownParser.parse(doc, heading: heading)

            XCTAssertEqual(first, second, "Non-deterministic PinnedMarkdownParser seed=\(seed) iter=\(iter)")
            for (offset, item) in first.items.enumerated() {
                XCTAssertEqual(item.id, offset, "Non-sequential item id seed=\(seed) iter=\(iter)")
                XCTAssertFalse(item.text.isEmpty, "Empty pinned item text seed=\(seed) iter=\(iter)")
            }
            if first.month == nil {
                XCTAssertFalse(first.isStale(), "nil month must not be stale seed=\(seed) iter=\(iter)")
            }
        }
    }

    // MARK: - CalendarQuickParser

    func testCalendarQuickParserFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed)
        let calendars = makeTestCalendars()
        let baseNow = Date(timeIntervalSince1970: 1_798_000_000)

        for iter in 0..<iters {
            let cal = rng.pick(calendars)
            let now = baseNow.addingTimeInterval(Double(rng.nextInt(in: -365...365)) * 86_400 + Double(rng.nextInt(in: 0...86_399)))
            let input = randomCalendarInput(rng: &rng)
            let dayOffset = rng.nextInt(in: -5...30)
            let duration = rng.pick([-60, 0, 10, 15, 30, 60, 180, 1440])
            let forceAllDay = rng.nextBool(trueProbabilityPercent: 15)

            if let draft = CalendarQuickParser.parse(
                input,
                defaultDayOffset: dayOffset,
                defaultDurationMinutes: duration,
                forceAllDay: forceAllDay,
                now: now,
                calendar: cal
            ) {
                XCTAssertFalse(draft.title.isEmpty, "Empty draft title for input=\(input) seed=\(seed) iter=\(iter)")
                XCTAssertGreaterThanOrEqual(
                    draft.endDate,
                    draft.startDate,
                    "Inverted interval start=\(draft.startDate) end=\(draft.endDate) input=\(input) seed=\(seed) iter=\(iter)"
                )
                if draft.isAllDay {
                    XCTAssertFalse(draft.hasExplicitTime, "All-day draft has explicit time seed=\(seed) iter=\(iter)")
                    XCTAssertFalse(draft.hasExplicitDuration, "All-day draft has explicit duration seed=\(seed) iter=\(iter)")
                }
            }
        }

        // Targeted invalid / boundary inputs.
        let boundaryInputs = [
            "", "   ", "25:99 坏时间", "12:60 开会", "2月30日 聚餐", "13/45 复盘",
            "23:50-00:30 跨夜", "09:00-09:00 同点", "23:30-23:30 零时长",
            "全天", "all-day", "明天 25点 开会", "后天 下午13:99 聊天", "10:00-09:00 倒挂",
            "买 300 块咖啡", "Review PR #1234", "2026/12/24 14:30",
        ]
        for input in boundaryInputs {
            if let draft = CalendarQuickParser.parse(input, now: baseNow, calendar: calendars[0]) {
                XCTAssertGreaterThanOrEqual(
                    draft.endDate,
                    draft.startDate,
                    "Boundary input produced inverted interval: \(input)"
                )
                XCTAssertFalse(draft.title.isEmpty, "Boundary input produced empty title: \(input)")
            }
        }
    }

    // MARK: - DayBoundary, DayRangePolicy, TodoOrdering

    func testDayBoundaryAndRangePolicyFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed)
        let calendars = makeTestCalendars()
        let baseDate = Date(timeIntervalSince1970: 1_793_500_000) // near 2026-11 DST transition

        for iter in 0..<iters {
            let cal = rng.pick(calendars)
            let rawCutoff = rng.nextInt(in: -2000...3000)
            let boundary = DayBoundary(cutoffMinutes: rawCutoff)
            XCTAssertTrue((0...1439).contains(boundary.cutoffMinutes), "Unclamped cutoffMinutes seed=\(seed) iter=\(iter)")
            XCTAssertTrue((0...23).contains(boundary.hour), "Invalid hour seed=\(seed) iter=\(iter)")
            XCTAssertTrue((0...59).contains(boundary.minute), "Invalid minute seed=\(seed) iter=\(iter)")
            XCTAssertEqual(
                DayBoundary(timeString: boundary.formatted),
                boundary,
                "DayBoundary timeString round-trip failed seed=\(seed) iter=\(iter)"
            )

            let offsetHours = rng.nextInt(in: -4000...4000)
            let ref = baseDate.addingTimeInterval(Double(offsetHours) * 3600 + Double(rng.nextInt(in: 0...3599)))
            let logicalDay = boundary.logicalDay(for: ref, calendar: cal)
            let interval = boundary.interval(forLogicalDay: logicalDay, calendar: cal)
            XCTAssertGreaterThanOrEqual(interval.end, interval.start, "Inverted DayBoundary interval seed=\(seed) iter=\(iter)")
            XCTAssertGreaterThanOrEqual(interval.duration, 0, "Negative duration seed=\(seed) iter=\(iter)")

            let lookbackDays = rng.nextInt(in: -10...120)
            let bounds = boundary.lookbackInterval(days: lookbackDays, referenceDate: ref, calendar: cal)
            XCTAssertLessThanOrEqual(bounds.oldestLogicalDay, bounds.logicalToday, "Inverted lookback bounds seed=\(seed) iter=\(iter)")
            XCTAssertFalse(
                boundary.isLogicalToday(logicalDay, relativeTo: ref, calendar: cal)
                    && boundary.isLogicalYesterday(logicalDay, relativeTo: ref, calendar: cal),
                "Day cannot be both today and yesterday seed=\(seed) iter=\(iter)"
            )

            // DayRangePolicy invariants.
            let rawMin = rng.nextInt(in: -50...100)
            let rawMax = rng.nextInt(in: -50...500)
            let customMin = min(rawMin, rawMax)
            let customMax = max(rawMin, rawMax)
            let customDefaults = customMin == customMax ? [customMin] : [customMin, customMax]
            let policies = [
                DayRangePolicy.diary,
                DayRangePolicy.calendar,
                DayRangePolicy(defaultPresets: customDefaults, minDays: rawMin, maxDays: rawMax),
            ]
            for policy in policies {
                let candidate = rng.nextInt(in: -1000...1000)
                let clamped = policy.clamp(candidate)
                XCTAssertTrue(policy.allowedRange.contains(clamped), "clamp out of range seed=\(seed) iter=\(iter)")
                XCTAssertEqual(policy.clamp(clamped), clamped, "clamp not idempotent seed=\(seed) iter=\(iter)")

                let rawPresets: [Int]? = rng.nextBool(trueProbabilityPercent: 15) ? nil : (0..<rng.nextInt(in: 0...8)).map { _ in
                    rng.nextInt(in: -10...400)
                }
                let normalized = policy.normalizePresets(rawPresets)
                XCTAssertFalse(normalized.isEmpty, "normalizePresets returned empty seed=\(seed) iter=\(iter)")
                for val in normalized {
                    XCTAssertTrue(policy.allowedRange.contains(val), "normalized preset out of range seed=\(seed) iter=\(iter)")
                }
                for idx in 1..<normalized.count {
                    XCTAssertLessThan(normalized[idx - 1], normalized[idx], "normalized presets not strictly sorted seed=\(seed) iter=\(iter)")
                }

                let saved = rng.nextInt(in: -100...500)
                let configured: Int? = rng.nextBool(trueProbabilityPercent: 25) ? nil : rng.nextInt(in: -100...500)
                let resolved = policy.resolveInitial(saved: saved, configured: configured)
                XCTAssertTrue(policy.allowedRange.contains(resolved), "resolveInitial out of range seed=\(seed) iter=\(iter)")
                if policy.allowedRange.contains(saved) {
                    XCTAssertEqual(resolved, saved, "resolveInitial did not preserve valid saved seed=\(seed) iter=\(iter)")
                }
                XCTAssertEqual(policy.isCustom(resolved, presets: normalized), !normalized.contains(resolved))
            }
        }
    }

    func testTodoOrderingFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed)
        let baseDate = Date(timeIntervalSince1970: 1_798_000_000)

        for iter in 0..<iters {
            let count = rng.nextInt(in: 0...25)
            let days = (0..<3).map { baseDate.addingTimeInterval(Double($0) * 86_400) }
            let paths: [String?] = [nil, "", "/v/a.md", "/v/b.md"]
            let priorities: [TaskPriority?] = [nil, .a, .b, .c]

            let items = (0..<count).map { idx -> TodoSortKey in
                let isPinned = rng.nextBool(trueProbabilityPercent: 30)
                let pinnedAt: Date? = isPinned && rng.nextBool(trueProbabilityPercent: 80)
                    ? baseDate.addingTimeInterval(Double(rng.nextInt(in: 0...5) * 60))
                    : nil
                let path = rng.pick(paths)
                let lineIndex: Int? = (path != nil && rng.nextBool(trueProbabilityPercent: 85))
                    ? rng.nextInt(in: 0...10)
                    : nil
                return TodoSortKey(
                    isPinned: isPinned,
                    pinnedAt: pinnedAt,
                    priority: rng.pick(priorities),
                    statusRank: rng.nextInt(in: 0...2),
                    day: rng.pick(days),
                    timestamp: baseDate.addingTimeInterval(Double(rng.nextInt(in: 0...4) * 300)),
                    obsidianFilePath: path,
                    obsidianLineIndex: lineIndex,
                    stableID: "item-\(idx)"
                )
            }

            // Strict weak ordering axioms: irreflexive, asymmetric, transitive (sampled for small count).
            for a in items {
                XCTAssertFalse(TodoOrdering.isBefore(a, a), "Ordering not irreflexive seed=\(seed) iter=\(iter)")
            }
            for i in 0..<items.count {
                for j in 0..<items.count where TodoOrdering.isBefore(items[i], items[j]) {
                    XCTAssertFalse(
                        TodoOrdering.isBefore(items[j], items[i]),
                        "Ordering not asymmetric seed=\(seed) iter=\(iter)"
                    )
                }
            }
            if items.count <= 12 {
                for i in 0..<items.count {
                    for j in 0..<items.count where TodoOrdering.isBefore(items[i], items[j]) {
                        for k in 0..<items.count where TodoOrdering.isBefore(items[j], items[k]) {
                            XCTAssertTrue(
                                TodoOrdering.isBefore(items[i], items[k]),
                                "Ordering not transitive seed=\(seed) iter=\(iter)"
                            )
                        }
                    }
                }
            }

            let sorted = items.sorted(by: TodoOrdering.isBefore)
            // Exact element multiset preserved.
            XCTAssertEqual(sorted.count, items.count, "Sorted count mismatch seed=\(seed) iter=\(iter)")
            let beforeBag = Dictionary(grouping: items.map(\.stableID), by: { $0 }).mapValues(\.count)
            let afterBag = Dictionary(grouping: sorted.map(\.stableID), by: { $0 }).mapValues(\.count)
            XCTAssertEqual(afterBag, beforeBag, "Sorted multiset mismatch seed=\(seed) iter=\(iter)")

            // Determinism across shuffled input permutations.
            let permuted = shuffle(items, rng: &rng)
            let sortedPermuted = permuted.sorted(by: TodoOrdering.isBefore)
            XCTAssertEqual(sortedPermuted, sorted, "Ordering not permutation-deterministic seed=\(seed) iter=\(iter)")

            // Adjacent monotonicity: pinned before unpinned.
            if sorted.count > 1 {
                for idx in 1..<sorted.count {
                    if sorted[idx].isPinned {
                        XCTAssertTrue(sorted[idx - 1].isPinned, "Unpinned preceded pinned seed=\(seed) iter=\(iter)")
                    }
                }
            }
        }
    }

    func testDoneOrderingAndSearchQueryFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed)
        let baseDate = Date(timeIntervalSince1970: 1_798_000_000)

        for iter in 0..<iters {
            let count = rng.nextInt(in: 0...15)
            let days = (0..<3).map { baseDate.addingTimeInterval(Double($0) * 86_400) }
            let paths: [String?] = [nil, "", "/v/a.md", "/v/b.md"]

            let keys = (0..<count).map { idx -> DoneSortKey in
                let path = rng.pick(paths)
                let lineIndex: Int? = (path != nil && rng.nextBool(trueProbabilityPercent: 85))
                    ? rng.nextInt(in: 0...10)
                    : nil
                return DoneSortKey(
                    logicalDay: rng.pick(days),
                    timestamp: baseDate.addingTimeInterval(Double(rng.nextInt(in: 0...4) * 300)),
                    obsidianFilePath: path,
                    obsidianLineIndex: lineIndex,
                    stableID: "done-\(idx)"
                )
            }

            for a in keys {
                XCTAssertFalse(DoneOrdering.isBefore(a, a), "DoneOrdering not irreflexive seed=\(seed) iter=\(iter)")
            }
            for i in 0..<keys.count {
                for j in 0..<keys.count where DoneOrdering.isBefore(keys[i], keys[j]) {
                    XCTAssertFalse(DoneOrdering.isBefore(keys[j], keys[i]), "DoneOrdering not asymmetric seed=\(seed) iter=\(iter)")
                }
            }
            if keys.count <= 12 {
                for i in 0..<keys.count {
                    for j in 0..<keys.count where DoneOrdering.isBefore(keys[i], keys[j]) {
                        for k in 0..<keys.count where DoneOrdering.isBefore(keys[j], keys[k]) {
                            XCTAssertTrue(DoneOrdering.isBefore(keys[i], keys[k]), "DoneOrdering not transitive seed=\(seed) iter=\(iter)")
                        }
                    }
                }
            }

            let sorted = keys.sorted(by: DoneOrdering.isBefore)
            let permuted = shuffle(keys, rng: &rng).sorted(by: DoneOrdering.isBefore)
            XCTAssertEqual(permuted, sorted, "DoneOrdering not permutation-deterministic seed=\(seed) iter=\(iter)")

            // SearchQuery invariants
            let rawFragments = ["", " ", "Outline", "outline", "Ｏｕｔｌｉｎｅ", "ＰＲ", "pr", "14", "１４", "Café", "cafe", "刘海记", "todo", "\t", "\n"]
            let rawQuery = (0..<rng.nextInt(in: 0...4)).map { _ in rng.pick(rawFragments) }.joined(separator: " ")
            let query = SearchQuery(rawQuery)
            let primary = (0..<rng.nextInt(in: 0...4)).map { _ in rng.pick(rawFragments) }.joined(separator: " ")
            let secondary: [String?] = [rng.pick(rawFragments), nil, rng.pick(rawFragments)]
            let allFields: [String?] = [primary] + secondary

            let matched = query.matches(fields: allFields)
            let scored = query.score(primary: primary, secondary: secondary)
            XCTAssertEqual(scored != nil, matched, "score != nil must equal matches seed=\(seed) iter=\(iter)")
            if query.isEmpty {
                XCTAssertTrue(matched, "Empty query must match all fields seed=\(seed) iter=\(iter)")
                XCTAssertEqual(scored, 0, "Empty query must score 0 seed=\(seed) iter=\(iter)")
            }
            XCTAssertEqual(SearchQuery(rawQuery.lowercased()).matches(fields: allFields), matched, "Case invariance violated seed=\(seed) iter=\(iter)")
        }
    }

    // MARK: - OutlineTreeBuilder & AppleNotesOutlineCodec

    func testOutlineTreeBuilderAndAppleNotesCodecFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed)

        for iter in 0..<iters {
            let indents = ["", "  ", "    ", "\t", "      ", "\t\t", "\t  "]
            let bullets = ["- ", "* ", "1. ", ""]
            let bodies = ["Task A", "Child [[Note]]", "Sub <tag> & \"q\"", "Note <!-- c --> ^id", "中文子块"]
            let count = rng.nextInt(in: 0...14)
            let rawLines = (0..<count).map { _ -> String in
                if rng.nextBool(trueProbabilityPercent: 12) { return "   " }
                return rng.pick(indents) + rng.pick(bullets) + rng.pick(bodies)
            }

            let first = OutlineTreeBuilder.buildTree(from: rawLines)
            let second = OutlineTreeBuilder.buildTree(from: rawLines)
            XCTAssertEqual(first, second, "Non-deterministic OutlineTreeBuilder seed=\(seed) iter=\(iter)")

            func verifyNode(_ node: OutlineBlockNode, expectedDepth: Int) {
                XCTAssertEqual(node.depth, expectedDepth, "Unexpected node depth seed=\(seed) iter=\(iter)")
                XCTAssertTrue(rawLines.indices.contains(node.lineOffset), "Out-of-bounds lineOffset seed=\(seed) iter=\(iter)")
                XCTAssertFalse(node.text.isEmpty, "Empty node text seed=\(seed) iter=\(iter)")
                let computed = node.children.reduce(0) { $0 + 1 + $1.descendantCount }
                XCTAssertEqual(node.descendantCount, computed, "descendantCount mismatch seed=\(seed) iter=\(iter)")
                for child in node.children {
                    verifyNode(child, expectedDepth: expectedDepth + 1)
                }
            }
            for root in first {
                verifyNode(root, expectedDepth: 0)
            }

            let title = "2026-12-29"
            let mdLines = (0..<rng.nextInt(in: 0...8)).map { _ in
                rng.pick(["", "\t", "\t\t", "  "]) + "- " + rng.pick(["TODO A <1> & 2", "DOING B", "PAUSED C", "子项说明"])
            }
            let md = mdLines.joined(separator: "\n")
            let html = AppleNotesOutlineCodec.encodeHTML(title: title, markdownBody: md)
            XCTAssertTrue(html.hasPrefix("<div><b>\(title)</b></div>"), "Missing title header seed=\(seed) iter=\(iter)")

            let simulatedPlaintextLines = [title] + (rng.nextBool() ? ["", "\u{00A0}"] : []) + mdLines.map { line in
                var leading = 0
                var idx = line.startIndex
                while idx < line.endIndex {
                    if line[idx] == "\t" { leading += 4 }
                    else if line[idx] == " " { leading += 1 }
                    else { break }
                    idx = line.index(after: idx)
                }
                return String(repeating: "\u{00A0}", count: leading) + String(line[idx...])
            }
            let decoded = AppleNotesOutlineCodec.decodePlaintextToMarkdown(
                plaintext: simulatedPlaintextLines.joined(separator: "\n"),
                expectedTitle: title
            )
            let decodedLines = decoded.isEmpty ? [] : decoded.dropLast().components(separatedBy: "\n")
            XCTAssertEqual(decodedLines.count, mdLines.count, "Round-trip line count mismatch seed=\(seed) iter=\(iter)")
        }
    }

    // MARK: - Generators

    private func makeTestCalendars() -> [Calendar] {
        let identifiers = ["UTC", "Asia/Shanghai", "America/New_York", "Europe/London"]
        return identifiers.map { id in
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: id) ?? TimeZone(secondsFromGMT: 0)!
            return cal
        }
    }

    private func shuffle<T>(_ input: [T], rng: inout SplitMix64) -> [T] {
        var copy = input
        guard copy.count > 1 else { return copy }
        for i in stride(from: copy.count - 1, through: 1, by: -1) {
            let j = rng.nextInt(in: 0...i)
            copy.swapAt(i, j)
        }
        return copy
    }

    private func randomObsidianMarkdown(rng: inout SplitMix64) -> String {
        if rng.nextBool(trueProbabilityPercent: 10) {
            return ""
        }
        let sep = rng.nextBool(trueProbabilityPercent: 30) ? "\r\n" : "\n"
        var lines: [String] = []

        if rng.nextBool(trueProbabilityPercent: 45) {
            lines.append("---")
            lines.append("journal: 每日")
            if rng.nextBool(trueProbabilityPercent: 85) {
                lines.append(rng.pick(["---", "..."]))
            }
        }

        let bullets = ["- ", "* ", "  - ", "\t- "]
        let markers = ["[ ] ", "[x] ", "[X] ", "[] ", "[~] ", "TODO ", "todo ", "TOREVIEW ", "DONE ", "DOING ", "UNKNOWN "]
        let priorities = ["", "[#A] ", "[#B] ", "[#c] ", "[#Z] "]
        let times = ["", "**09:30** ", "**23：59** "]
        let bodies = [
            "买咖啡豆",
            "Ship 🚀 [[outline sidebar|Outline Sidebar]]",
            "🤖 自动总结条目",
            "检查 PR <!-- ad-turn:abc123:1 -->",
            "完成 [[项目#标题|别名]] ^blk-1",
            "   ",
            String(repeating: "长文本", count: 80),
            "带注释 <!-- meta --> ^id_42",
        ]

        let lineCount = rng.nextInt(in: 0...18)
        for _ in 0..<lineCount {
            switch rng.nextInt(in: 0...9) {
            case 0:
                lines.append("")
            case 1:
                lines.append(rng.pick(["# 标题", "## 正在做", "### 子标题", "<!-- agent-deck:layout:start -->", "<!-- agent-deck:layout:end -->"]))
            case 2:
                lines.append(rng.pick(["```markdown", "```", "~~~"]))
            case 3:
                lines.append("plain text \(rng.pick(bodies))")
            default:
                lines.append(rng.pick(bullets) + rng.pick(times) + rng.pick(markers) + rng.pick(priorities) + rng.pick(bodies))
            }
        }

        var doc = lines.joined(separator: sep)
        if rng.nextBool(trueProbabilityPercent: 60) {
            doc += sep
        }
        return doc
    }

    private func randomWikiLinkText(rng: inout SplitMix64) -> String {
        let fragments = [
            "", " ", "普通文本", "[[", "]]", "[[a]]", "[[a|b]]", "[[a#h]]", "[[a#h|alias]]",
            "[[a#^blk]]", "[[]]", "[[   ]]", "[[|alias]]", "[[#heading]]", "[[#]]", "[[a|]]",
            "[[nested [[inner]]]]", "[[unclosed", "[[line1\nline2]]", "[[cr\rline]]", "[[crlf\r\nline]]",
            "[[中文笔记|显示名]]", "[[🚀|rocket]]", "[[a|b|c]]", "[[a#b#c]]", "[[emoji 👨‍👩‍👧‍👦]]",
        ]
        let count = rng.nextInt(in: 0...10)
        return (0..<count).map { _ in rng.pick(fragments) }.joined()
    }

    private func randomPipelineMarkdown(
        stages: [MarkdownPipelineStage],
        doneTitle: String,
        rng: inout SplitMix64
    ) -> String {
        let sep = rng.nextBool(trueProbabilityPercent: 25) ? "\r\n" : "\n"
        var lines: [String] = []
        if rng.nextBool(trueProbabilityPercent: 40) {
            lines.append("---")
            lines.append("title: Pipeline")
            lines.append("---")
        }

        let itemBodies = ["选题 A", "Clip [[Ref|参考]]", "Video 🎬", "带注释 <!-- note --> ^id1", "   "]
        let count = rng.nextInt(in: 0...16)
        for _ in 0..<count {
            switch rng.nextInt(in: 0...8) {
            case 0:
                lines.append("")
            case 1:
                if !stages.isEmpty {
                    let s = rng.pick(stages)
                    let headingText = (!s.aliases.isEmpty && rng.nextBool()) ? rng.pick(s.aliases) : s.title
                    lines.append("## \(headingText)")
                } else {
                    lines.append("## Misc")
                }
            case 2:
                lines.append("## \(doneTitle.isEmpty ? "Unrelated" : doneTitle)")
            case 3:
                lines.append(rng.pick(["# Top Title", "## Other Notes", "```", "~~~"]))
            case 4:
                lines.append("  - child detail \(rng.nextInt(in: 1...9))")
            default:
                let bullet = rng.pick(["- ", "* "])
                let box = rng.pick(["", "[ ] ", "[x] ", "[X] "])
                lines.append(bullet + box + rng.pick(itemBodies))
            }
        }
        var doc = lines.joined(separator: sep)
        if rng.nextBool(trueProbabilityPercent: 60) {
            doc += sep
        }
        return doc
    }

    private func randomPinnedMarkdown(heading: String, rng: inout SplitMix64) -> String {
        let sep = rng.nextBool(trueProbabilityPercent: 25) ? "\r\n" : "\n"
        var lines: [String] = []
        if rng.nextBool(trueProbabilityPercent: 40) {
            lines.append("---")
            lines.append("title: Goals")
            lines.append("---")
        }
        let entries = [
            "## \(heading) (2026-12)",
            "## \(heading) (2025-1)",
            "## \(heading)",
            "## Other",
            "```markdown",
            "```",
            "- 【内容】发两条视频",
            "- [Health] Walk 30 min",
            "- [x] [Dev] Ship fix",
            "- [ ] Plain task",
            "- [] Broken tag",
            "- 【】Empty CJK tag",
            "- [unclosed tag",
            "* Star item 🚀",
            "-    ",
            "",
        ]
        let count = rng.nextInt(in: 0...14)
        for _ in 0..<count {
            lines.append(rng.pick(entries))
        }
        return lines.joined(separator: sep) + (rng.nextBool() ? sep : "")
    }

    private func randomCalendarInput(rng: inout SplitMix64) -> String {
        let tokens = [
            "", "今天", "明天", "后天", "today", "tomorrow", "tmr",
            "全天", "all-day", "all day",
            "12月24日", "2月30日", "13月1日", "1/2", "13/45", "0/0",
            "09:00", "25:99", "12:60", "23：59", "9点半", "25点10分", "12am", "12pm", "0am",
            "09:00-10:30", "23:30-00:30", "14:00-13:00", "下午2点到4点半", "9am-11am",
            "开会", "Review PR #42", "买 300 块咖啡", "🎉 聚餐", ",", "，", "   ",
        ]
        let count = rng.nextInt(in: 0...6)
        return (0..<count).map { _ in rng.pick(tokens) }.joined(separator: " ")
    }

    // MARK: - OutlineEditorEngine & OutlineMarkdownFormatter

    func testOutlineEditorEngineAndFormatterFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed)
        let fragments = [
            "", " ", "\t", "  ", "    ", "\n", "\r\n", "\u{200B}", OutlineEditorEngine.softBreakToken,
            "hello", "刘海记", "[[笔记]]", "[[a|b]]", "[text]", "【文字】", "🚀", "- item", "* bullet", "TODO task",
        ]
        let insertChars = ["(", ")", "[", "]", "{", "}", "<", ">", "\"", "'", "`", "（", "）", "【", "】", "「", "」", "“", "”", "a", "中", ""]

        for iter in 0..<iters {
            let text = (0..<rng.nextInt(in: 0...8)).map { _ in rng.pick(fragments) }.joined()
            let collapsed = OutlineEditorEngine.collapseSoftBreaks(text)
            XCTAssertFalse(collapsed.contains("\u{200B}"), "ZWS leaked seed=\(seed) iter=\(iter)")
            XCTAssertFalse(collapsed.contains("\r"), "CR leaked seed=\(seed) iter=\(iter)")

            let nsLen = (text as NSString).length
            let loc = nsLen == 0 ? 0 : rng.nextInt(in: 0...nsLen)
            let len = loc == nsLen ? 0 : rng.nextInt(in: 0...(nsLen - loc))
            let sel = NSRange(location: loc, length: len)

            let edits: [TextSelectionEdit?] = [
                OutlineEditorEngine.pairWrapEdit(in: text, selection: sel, insertedChar: rng.pick(insertChars)),
                OutlineEditorEngine.softBreakDeleteEdit(in: text, selection: sel),
                OutlineEditorEngine.bulletBackspaceEdit(in: text, selection: sel),
                OutlineEditorEngine.shiftReturnBulletEdit(in: text, selection: sel, indentChildFromTopLevel: rng.nextBool()),
                OutlineEditorEngine.outlineReturnEdit(in: text, selection: sel),
                OutlineEditorEngine.indentLinesEdit(in: text, selection: sel, outdent: rng.nextBool()),
            ]
            for edit in edits.compactMap({ $0 }) {
                XCTAssertGreaterThanOrEqual(edit.replaceRange.location, 0, "Negative replaceRange seed=\(seed) iter=\(iter)")
                XCTAssertLessThanOrEqual(edit.replaceRange.location + edit.replaceRange.length, nsLen, "replaceRange overflow seed=\(seed) iter=\(iter)")
                let updated = (text as NSString).replacingCharacters(in: edit.replaceRange, with: edit.replacement) as NSString
                XCTAssertGreaterThanOrEqual(edit.newSelection.location, 0, "Negative newSelection seed=\(seed) iter=\(iter)")
                XCTAssertLessThanOrEqual(edit.newSelection.location + edit.newSelection.length, updated.length, "newSelection overflow seed=\(seed) iter=\(iter)")
            }

            let formatted = OutlineMarkdownFormatter.formatOutlineLines(
                text,
                defaultKeyword: rng.pick(["TODO", "DONE", ""]),
                priority: rng.pick([nil, .a, .b, .c])
            )
            for line in formatted {
                XCTAssertFalse(line.trimmingCharacters(in: .whitespaces).isEmpty, "Blank formatted line seed=\(seed) iter=\(iter)")
            }

            let childLines = (0..<rng.nextInt(in: 0...6)).map { _ in
                rng.pick(["", "  ", "\t", "\t\t", "    "]) + rng.pick(["- child", "* note", "1. step", "plain [[link]]", "   "])
            }
            for row in OutlineMarkdownFormatter.displayChildLines(childLines) {
                XCTAssertTrue((0...4).contains(row.depth), "Child depth out of bounds seed=\(seed) iter=\(iter)")
                XCTAssertFalse(row.text.isEmpty, "Empty child display text seed=\(seed) iter=\(iter)")
            }
        }
    }

    // MARK: - TodoOrdering.isBeforeLatest & TodoWikiLinkGrouping

    func testTodoLatestAndKeywordGroupingFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed)
        let baseDate = Date(timeIntervalSince1970: 1_798_000_000)

        struct FuzzEntry: Equatable {
            let id: String
            let raw: String
            let key: TodoSortKey
        }

        for iter in 0..<iters {
            let count = rng.nextInt(in: 0...14)
            let days = (0..<3).map { baseDate.addingTimeInterval(Double($0) * 86_400) }
            let paths: [String?] = [nil, "/v/a.md", "/v/b.md"]
            let rawPool = [
                "普通待办", "修 [[刘海记]]", "给 [[刘海记|NotchPad]] 加分组",
                "完善 [[outline sidebar#思维链]]", "[[A]] 和 [[B]]", "[[]]",
            ]

            let entries = (0..<count).map { idx -> FuzzEntry in
                let path = rng.pick(paths)
                return FuzzEntry(
                    id: "e-\(idx)",
                    raw: rng.pick(rawPool),
                    key: TodoSortKey(
                        isPinned: rng.nextBool(trueProbabilityPercent: 25),
                        pinnedAt: rng.nextBool() ? baseDate.addingTimeInterval(Double(rng.nextInt(in: 0...3) * 60)) : nil,
                        priority: rng.pick([nil, .a, .b, .c]),
                        day: rng.pick(days),
                        timestamp: baseDate.addingTimeInterval(Double(rng.nextInt(in: 0...4) * 300)),
                        obsidianFilePath: path,
                        obsidianLineIndex: path == nil ? nil : rng.nextInt(in: 0...10),
                        stableID: "e-\(idx)"
                    )
                )
            }

            let keys = entries.map(\.key)
            for a in keys {
                XCTAssertFalse(TodoOrdering.isBeforeLatest(a, a), "isBeforeLatest not irreflexive seed=\(seed) iter=\(iter)")
            }
            for i in 0..<keys.count {
                for j in 0..<keys.count where TodoOrdering.isBeforeLatest(keys[i], keys[j]) {
                    XCTAssertFalse(TodoOrdering.isBeforeLatest(keys[j], keys[i]), "isBeforeLatest not asymmetric seed=\(seed) iter=\(iter)")
                    for k in 0..<keys.count where TodoOrdering.isBeforeLatest(keys[j], keys[k]) {
                        XCTAssertTrue(TodoOrdering.isBeforeLatest(keys[i], keys[k]), "isBeforeLatest not transitive seed=\(seed) iter=\(iter)")
                    }
                }
            }

            let latestSorted = keys.sorted(by: TodoOrdering.isBeforeLatest)
            XCTAssertEqual(shuffle(keys, rng: &rng).sorted(by: TodoOrdering.isBeforeLatest), latestSorted, "isBeforeLatest not permutation-deterministic seed=\(seed) iter=\(iter)")

            let grouped = TodoWikiLinkGrouping.group(entries, rawTitle: \.raw, sortKey: \.key)
            let groupedPermuted = TodoWikiLinkGrouping.group(shuffle(entries, rng: &rng), rawTitle: \.raw, sortKey: \.key)
            XCTAssertEqual(grouped.map(\.key.id), groupedPermuted.map(\.key.id), "Grouping keys not permutation-deterministic seed=\(seed) iter=\(iter)")
            XCTAssertEqual(grouped.map { $0.items.map(\.id) }, groupedPermuted.map { $0.items.map(\.id) }, "Grouped items not permutation-deterministic seed=\(seed) iter=\(iter)")

            let flatIDs = grouped.flatMap { $0.items.map(\.id) }.sorted()
            XCTAssertEqual(flatIDs, entries.map(\.id).sorted(), "Grouping dropped or duplicated items seed=\(seed) iter=\(iter)")
            if let ungroupedIdx = grouped.firstIndex(where: { $0.key.isUngrouped }) {
                XCTAssertEqual(ungroupedIdx, grouped.count - 1, "Ungrouped section must be last seed=\(seed) iter=\(iter)")
            }
        }
    }

    // MARK: - SemanticVersion & ReleaseUpdateParser

    func testSemanticVersionAndReleaseParserFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed)

        for iter in 0..<iters {
            let versions: [SemanticVersion] = (0..<8).compactMap { _ in
                let rawPre = rng.nextBool(trueProbabilityPercent: 35)
                    ? "-\(rng.pick(["alpha", "beta", "rc"])).\(rng.nextInt(in: 0...10))"
                    : ""
                let prefix = rng.nextBool() ? "v" : ""
                let core = rng.nextBool(trueProbabilityPercent: 25)
                    ? "\(rng.nextInt(in: 0...5)).\(rng.nextInt(in: 0...12))"
                    : "\(rng.nextInt(in: 0...5)).\(rng.nextInt(in: 0...12)).\(rng.nextInt(in: 0...20))"
                let raw = "\(prefix)\(core)\(rawPre)"
                guard let parsed = SemanticVersion(raw) else {
                    XCTFail("Failed to parse valid version \(raw) seed=\(seed) iter=\(iter)")
                    return nil
                }
                XCTAssertEqual(SemanticVersion(parsed.displayString), parsed, "displayString round-trip failed for \(raw) seed=\(seed) iter=\(iter)")
                return parsed
            }

            for a in versions {
                XCTAssertFalse(a < a, "SemanticVersion not irreflexive seed=\(seed) iter=\(iter)")
            }
            for i in 0..<versions.count {
                for j in 0..<versions.count where versions[i] < versions[j] {
                    XCTAssertFalse(versions[j] < versions[i], "SemanticVersion not asymmetric seed=\(seed) iter=\(iter)")
                    for k in 0..<versions.count where versions[j] < versions[k] {
                        XCTAssertTrue(versions[i] < versions[k], "SemanticVersion not transitive seed=\(seed) iter=\(iter)")
                    }
                }
            }

            let draft = rng.nextBool()
            let scheme = rng.pick(["https", "http", "javascript", "file", "ftp"])
            let tag = rng.pick(["v1.9.0", "2.0.0-beta.1", "invalid", ""])
            let payload = """
            {"tag_name":"\(tag)","name":"Release","html_url":"\(scheme)://example.com/rel","draft":\(draft)}
            """.data(using: .utf8)!
            let parsed = ReleaseUpdateParser.parseLatestRelease(from: payload)
            if draft || scheme != "https" || SemanticVersion(tag) == nil {
                XCTAssertNil(parsed, "Unsafe/invalid release accepted: draft=\(draft) scheme=\(scheme) tag=\(tag) seed=\(seed) iter=\(iter)")
            } else {
                XCTAssertNotNil(parsed, "Valid release rejected: seed=\(seed) iter=\(iter)")
            }
        }
    }

    // MARK: - InlineEntityParser

    func testInlineEntityParserFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed)
        let tokens = [
            "中文", "参考", "打开", " ", "，", "。", "(", ")", "[", "]", "`", "[[", "]]",
            "[[刘海记]]", "[[a/b.md|别名]]", "[[broken",
            "`swift test`", "`~/Library/Application Support/NotchPad/config.json`", "`main.c:12`", "`unclosed",
            "[HIG](https://developer.apple.com/design/human-interface-guidelines/typography)",
            "[doc](specs/SPEC.md)",
            "[Swift](https://en.wikipedia.org/wiki/Swift_(programming_language))",
            "https://github.com/MatsuriMW/notchpad/pull/26?tab=files&w=1",
            "www.apple.com/macos",
            "obsidian://open?vault=Main&file=SPEC.md",
            "file:///Users/demo/a.md",
            "mailto:hi@example.com",
            "https://",
            "~/claude/notchpad/build.sh",
            "/Users/demo/Sources/Theme.swift:18:4",
            "./scripts/verify-loop.py",
            "Sources/NotchPad/",
            "日记/2026_12_23.md",
            "SPEC.md",
            "config.json",
            "README.en.md",
            ".gitignore",
            "/plan",
            "/swarm",
            "A/B",
            "CI/CD",
            "12/25",
            "今天/明天",
            "Theme.cyan",
            "v1.9.0",
            "console.log(1)",
            "github.com",
            "\n",
        ]

        for iter in 0..<iters {
            let count = rng.nextInt(in: 1...14)
            let input = (0..<count).map { _ in rng.pick(tokens) }.joined()
            let segments = InlineEntityParser.parse(input)
            XCTAssertEqual(segments, InlineEntityParser.parse(input), "Non-deterministic InlineEntity parse seed=\(seed) iter=\(iter)")

            var prevWasPlain = false
            for seg in segments {
                switch seg {
                case .plain(let text):
                    XCTAssertFalse(text.isEmpty, "Empty plain segment seed=\(seed) iter=\(iter)")
                    XCTAssertFalse(prevWasPlain, "Consecutive plain segments seed=\(seed) iter=\(iter)")
                    prevWasPlain = true
                case .webLink(let web):
                    XCTAssertFalse(InlineEntityFormatter.formatWebLink(web).displayText.isEmpty, "Empty web display seed=\(seed) iter=\(iter)")
                    prevWasPlain = false
                case .filePath(let fp):
                    XCTAssertFalse(InlineEntityFormatter.formatFilePath(fp).fullCompactText.isEmpty, "Empty path display seed=\(seed) iter=\(iter)")
                    prevWasPlain = false
                case .fileName(let fn):
                    XCTAssertFalse(fn.displayText.isEmpty, "Empty filename display seed=\(seed) iter=\(iter)")
                    prevWasPlain = false
                case .wikiLink, .inlineCode:
                    prevWasPlain = false
                }
            }

            let actions = InlineEntityParser.extractActions(from: input)
            XCTAssertEqual(Set(actions).count, actions.count, "Duplicate extracted actions seed=\(seed) iter=\(iter)")
        }
    }

    func testTodoProgressFuzzInvariants() {
        let seed = fuzzSeed
        let iters = fuzzIterations
        var rng = SplitMix64(seed: seed ^ 0x51A7_9C2D)
        let tokens = [
            "0", "5", "9", "25", "50", "75", "100", "999", "-15", "+30",
            "０", "７", "５", "％", "－", "　", "%", " ", "%%", ".", "a", "完成", "\n",
        ]

        for iter in 0..<iters {
            let len = rng.nextInt(in: 0...5)
            let raw = (0..<len).map { _ in rng.pick(tokens) }.joined()
            if let parsed = TodoProgress.parse(raw) {
                XCTAssertTrue(
                    TodoProgress.allowedRange.contains(parsed),
                    "Out-of-range progress \(parsed) for \(raw.debugDescription) seed=\(seed) iter=\(iter)"
                )
                XCTAssertEqual(parsed, TodoProgress.parse(raw), "Non-deterministic parse seed=\(seed) iter=\(iter)")
            }

            let rawMap: [String: Int] = [
                raw: rng.nextInt(in: -200...300),
                "obs:/a.md|\(iter)": rng.nextInt(in: -50...150),
            ]
            let sanitized = TodoProgress.sanitizedMap(rawMap)
            for (k, v) in sanitized {
                XCTAssertFalse(k.isEmpty, "Empty key survived sanitize seed=\(seed) iter=\(iter)")
                XCTAssertTrue(TodoProgress.allowedRange.contains(v), "Out-of-range sanitized value \(v) seed=\(seed) iter=\(iter)")
            }

            let frac = Double(rng.nextInt(in: -300...300)) / 100.0
            let pct = TodoProgress.percent(fromFraction: frac)
            XCTAssertTrue(TodoProgress.allowedRange.contains(pct), "Out-of-range slider percent \(pct) for \(frac) seed=\(seed) iter=\(iter)")

            let p1 = rng.nextInt(in: -50...150)
            let p2 = rng.nextInt(in: -50...150)
            let width = Double(rng.nextInt(in: 0...1200))
            let w1 = TodoProgress.fillWidth(for: p1, in: width)
            let w2 = TodoProgress.fillWidth(for: p2, in: width)
            XCTAssertTrue(w1.isFinite && w1 >= 0 && w1 <= width, "Out-of-range fillWidth \(w1) for p=\(p1) w=\(width) seed=\(seed) iter=\(iter)")
            XCTAssertTrue(w2.isFinite && w2 >= 0 && w2 <= width, "Out-of-range fillWidth \(w2) for p=\(p2) w=\(width) seed=\(seed) iter=\(iter)")
            if p1 <= p2 {
                XCTAssertLessThanOrEqual(w1, w2, "Non-monotonic fillWidth for p1=\(p1) p2=\(p2) w=\(width) seed=\(seed) iter=\(iter)")
            }
            let clampedP1 = TodoProgress.clamp(p1)
            XCTAssertEqual(
                TodoProgress.showsEdgeIndicator(for: p1),
                clampedP1 > 0 && clampedP1 < 100,
                "Unexpected edge indicator for p=\(p1) seed=\(seed) iter=\(iter)"
            )

            let d1 = Double(rng.nextInt(in: -1500...1500))
            let d2 = Double(rng.nextInt(in: -1500...1500))
            let dragged1 = TodoProgress.draggedPercent(startPercent: p1, deltaX: d1, in: width)
            let dragged2 = TodoProgress.draggedPercent(startPercent: p1, deltaX: d2, in: width)
            XCTAssertTrue(
                TodoProgress.allowedRange.contains(dragged1),
                "Out-of-range draggedPercent \(dragged1) for p=\(p1) d=\(d1) w=\(width) seed=\(seed) iter=\(iter)"
            )
            if width > 0 && d1 <= d2 {
                XCTAssertLessThanOrEqual(
                    dragged1,
                    dragged2,
                    "Non-monotonic draggedPercent for p=\(p1) d1=\(d1) d2=\(d2) w=\(width) seed=\(seed) iter=\(iter)"
                )
            }
            XCTAssertFalse(
                TodoProgress.isEdgeHandleInteractive(for: 0, in: width),
                "0% handle should never be interactive seed=\(seed) iter=\(iter)"
            )
            XCTAssertFalse(
                TodoProgress.isEdgeHandleInteractive(for: 100, in: width),
                "100% handle should never be interactive seed=\(seed) iter=\(iter)"
            )
        }
    }
}
