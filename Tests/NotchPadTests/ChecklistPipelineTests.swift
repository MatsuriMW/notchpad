import XCTest
@testable import NotchPad
@testable import NotchPadCore

final class ChecklistPipelineTests: XCTestCase {
    private let boundary7am = DayBoundary(timeString: "07:00")!

    private func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        var comps = DateComponents()
        comps.calendar = Calendar.current
        comps.timeZone = Calendar.current.timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        return comps.date!
    }

    func testPipelineMonthPeriodHonorsDayBoundaryAndYearRollover() {
        let beforeCutoff = makeDate(year: 2027, month: 1, day: 1, hour: 5, minute: 30)
        XCTAssertEqual(
            PipelineMonthPeriod.current(for: beforeCutoff, boundary: boundary7am),
            PipelineMonthPeriod(year: 2026, month: 12)
        )

        let afterCutoff = makeDate(year: 2027, month: 1, day: 1, hour: 7, minute: 5)
        XCTAssertEqual(
            PipelineMonthPeriod.current(for: afterCutoff, boundary: boundary7am),
            PipelineMonthPeriod(year: 2027, month: 1)
        )

        let dec2026 = PipelineMonthPeriod(year: 2026, month: 12)
        XCTAssertEqual(dec2026.addingMonths(1), PipelineMonthPeriod(year: 2027, month: 1))
        XCTAssertEqual(dec2026.addingMonths(1).addingMonths(-1), dec2026)
        XCTAssertEqual(dec2026.displayLabel, "2026-12")
        XCTAssertLessThan(dec2026, PipelineMonthPeriod(year: 2027, month: 1))
    }

    func testPipelineFilePathTemplateDetectionAndResolution() {
        let monthly = "计划与总结/{{YYYY}}___{{MM}}.md"
        XCTAssertTrue(PipelineFilePathTemplate.hasDateTokens(monthly))
        XCTAssertTrue(PipelineFilePathTemplate.isMonthlyTemplate(monthly))
        XCTAssertFalse(PipelineFilePathTemplate.isMonthlyTemplate("选题/灵感收件箱.md"))
        XCTAssertFalse(PipelineFilePathTemplate.hasDateTokens("选题/灵感收件箱.md"))

        XCTAssertEqual(
            PipelineFilePathTemplate.resolve(monthly, month: PipelineMonthPeriod(year: 2026, month: 12)),
            "计划与总结/2026___12.md"
        )
        XCTAssertEqual(
            PipelineFilePathTemplate.resolve(monthly, month: PipelineMonthPeriod(year: 2027, month: 1)),
            "计划与总结/2027___01.md"
        )
        XCTAssertEqual(
            PipelineFilePathTemplate.resolve("journal-{{YYYY}}-{{M}}.md", month: PipelineMonthPeriod(year: 2027, month: 1)),
            "journal-2027-1.md"
        )

        let tmpl = "---\njournal: 每月\njournal-date: {{YYYY}}-{{MM}}-01\n---\n"
        XCTAssertEqual(
            PipelineFilePathTemplate.resolve(tmpl, month: PipelineMonthPeriod(year: 2027, month: 1)),
            "---\njournal: 每月\njournal-date: 2027-01-01\n---\n"
        )
    }

    func testChecklistParseAndAppendOnFrontmatterOnlyFile() {
        let fmOnly = "---\njournal: 每月\njournal-date: 2026-12-01\n---"
        XCTAssertTrue(ChecklistPipelineParser.parse(text: fmOnly, filePath: "/tmp/2026___12.md").isEmpty)

        guard case .success(let res) = ChecklistPipelineParser.appendOutline(
            to: fmOnly,
            rawText: "预约年度体检 #health\n\t带身份证\n\t- 确认空腹要求\n复盘十二月目标"
        ) else {
            return XCTFail("Expected appendOutline success")
        }

        XCTAssertEqual(res.addedCount, 2)
        XCTAssertFalse(res.updated.contains("## "))
        XCTAssertTrue(res.updated.contains("---\njournal: 每月\njournal-date: 2026-12-01\n---\n- [ ] 预约年度体检 #health\n"))
        XCTAssertTrue(res.updated.contains("\t- 带身份证\n\t- 确认空腹要求\n"))
        XCTAssertTrue(res.updated.contains("- [ ] 复盘十二月目标\n"))

        let items = ChecklistPipelineParser.parse(text: res.updated, filePath: "/tmp/2026___12.md")
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].title, "预约年度体检 #health")
        XCTAssertEqual(items[0].tags, ["#health"])
        XCTAssertEqual(items[0].childLineCount, 2)
        XCTAssertFalse(items[0].isDone)
        XCTAssertEqual(items[0].stageIndex, 0)
        XCTAssertEqual(items[1].title, "复盘十二月目标")
    }

    func testChecklistParsesMixedBulletsHeadingsIgnoresDividersAndCodeBlocks() {
        let doc = """
        ---
        journal: 每月
        journal-date: 2026-10-01
        ---
        - Plain open item
        \t- Nested note
        - ---
        ```markdown
        - [ ] Ignored inside code block
        ```
        ## 购物与改造
        - [ ] 换雨刮
        - [x] 补漆
        """
        let items = ChecklistPipelineParser.parse(text: doc, filePath: "/tmp/2026___10.md")
        XCTAssertEqual(items.map(\.title), ["Plain open item", "换雨刮", "补漆"])
        XCTAssertEqual(items[0].childLineCount, 1)
        XCTAssertNil(items[0].sectionTitle)
        XCTAssertFalse(items[0].isDone)
        XCTAssertEqual(items[1].sectionTitle, "购物与改造")
        XCTAssertFalse(items[1].isDone)
        XCTAssertTrue(items[2].isDone)
        XCTAssertNil(items[2].stageIndex)
    }

    func testChecklistToggleDonePreservesMetadataChildrenCRLFAndLineGuard() {
        let doc = "- Plain item <!-- keep --> ^id1\r\n\t- child\r\n- [ ] Boxed\r\n"
        let items = ChecklistPipelineParser.parse(text: doc, filePath: "/tmp/crlf.md")
        XCTAssertEqual(items.count, 2)

        guard case .success(let checkedPlain) = ChecklistPipelineParser.toggleDone(
            in: doc,
            lineIndex: items[0].lineIndex,
            expectedRawLine: items[0].rawLine,
            toDone: true
        ) else {
            return XCTFail("Expected plain bullet toggle success")
        }
        XCTAssertTrue(checkedPlain.contains("- [x] Plain item <!-- keep --> ^id1\r\n\t- child\r\n"))

        // Stale rawLine rejected
        XCTAssertEqual(
            ChecklistPipelineParser.toggleDone(
                in: checkedPlain,
                lineIndex: items[0].lineIndex,
                expectedRawLine: items[0].rawLine,
                toDone: false
            ),
            .failure(.lineChanged)
        )

        let reloaded = ChecklistPipelineParser.parse(text: checkedPlain, filePath: "/tmp/crlf.md")
        XCTAssertTrue(reloaded[0].isDone)
        guard case .success(let unchecked) = ChecklistPipelineParser.toggleDone(
            in: checkedPlain,
            lineIndex: reloaded[0].lineIndex,
            expectedRawLine: reloaded[0].rawLine,
            toDone: false
        ) else {
            return XCTFail("Expected uncheck success")
        }
        XCTAssertTrue(unchecked.contains("- [ ] Plain item <!-- keep --> ^id1\r\n\t- child\r\n"))
    }

    @MainActor
    func testMarkdownPipelineStoreAutoCreatesMonthlyFileWithTemplate() async throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("notchpad-monthly-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }

        let targetFile = tempDir.appendingPathComponent("计划与总结/2027___01.md").path
        let spec = TabSpec(
            type: .pipeline,
            title: "月度",
            file: targetFile,
            newFileTemplate: "---\njournal: 每月\njournal-date: {{YYYY}}-{{MM}}-01\n---\n",
            pipelineMode: .checklist,
            stages: [ListSpec(title: "本月")],
            doneTitle: "已完成",
            showDone: true
        )
        let store = MarkdownPipelineStore()
        let month = PipelineMonthPeriod(year: 2027, month: 1)
        let config = spec.markdownPipelineConfig(for: month)

        let result = await store.appendOutline(
            filePath: targetFile,
            rawText: "一月第一个目标\n\t拆解步骤",
            stageIndex: 0,
            targetSection: nil,
            config: config
        )
        guard case .success(let payload) = result else {
            return XCTFail("Expected auto-create append success, got \(result)")
        }
        XCTAssertEqual(payload.addedCount, 1)
        XCTAssertEqual(payload.document.items.count, 1)

        let written = try String(contentsOfFile: targetFile, encoding: .utf8)
        XCTAssertTrue(written.hasPrefix("---\njournal: 每月\njournal-date: 2027-01-01\n---\n"))
        XCTAssertTrue(written.contains("- [ ] 一月第一个目标\n\t- 拆解步骤\n"))
    }
}
