import XCTest
@testable import NotchPadCore

final class TagPipelineParserTests: XCTestCase {
    private let stages = [
        MarkdownPipelineStage(title: "Draft", tag: "draft"),
        MarkdownPipelineStage(title: "In Progress", tag: "in-progress"),
        MarkdownPipelineStage(title: "Recorded", tag: "recorded"),
    ]
    private let options = TagPipelineOptions(
        stageTagPrefix: "status",
        omitFirstStageTag: true,
        excludedStageTags: ["archived"]
    )

    func testParseStagesDoneExcludedAndSkipsMediaEmbeds() {
        let doc = """
        ---
        title: Pipeline
        ---

        ## Workflow
        - Untagged first item #video
        \t- Child bullet one
        - ![[demo-shot.png|640]]
        - ![diagram](assets/flow.png)
        - Active draft #status/in-progress #article
        - Finished clip #status/Published #video
        - Old discarded entry #status/archived #article

        ## Engineering
        - Recorded walkthrough #status/recorded #video
        """

        let items = TagPipelineParser.parse(
            text: doc,
            filePath: "/tmp/pipe.md",
            stages: stages,
            doneTitle: "Published",
            options: options
        )

        XCTAssertEqual(items.count, 5)
        XCTAssertEqual(items[0].stageIndex, 0)
        XCTAssertEqual(items[0].sectionTitle, "Workflow")
        XCTAssertEqual(items[0].tags, ["#video"])
        XCTAssertEqual(items[0].childLines, ["\t- Child bullet one"])

        XCTAssertEqual(items[1].stageIndex, 1)
        XCTAssertEqual(items[1].tags, ["#status/in-progress", "#article"])

        XCTAssertTrue(items[2].isDone)
        XCTAssertNil(items[2].stageIndex)

        XCTAssertTrue(items[3].isExcluded)
        XCTAssertNil(items[3].stageIndex)
        XCTAssertFalse(items[3].isDone)

        XCTAssertEqual(items[4].stageIndex, 2)
        XCTAssertEqual(items[4].sectionTitle, "Engineering")

        let headings = TagPipelineParser.sectionHeadings(in: doc)
        XCTAssertEqual(headings, ["Workflow", "Engineering"])
    }

    func testHeadingParserAlsoSkipsPureMediaEmbeds() {
        let doc = """
        ## Draft
        - ![[screenshot.png|400]]
        - ![cover](cover.jpg) <!-- note -->
        - Keep this item
        """
        let items = MarkdownPipelineParser.parse(text: doc, filePath: "/tmp/h.md", stages: stages, doneTitle: "Published")
        XCTAssertEqual(items.map(\.title), ["Keep this item"])
    }

    func testMoveItemInPlacePreservesSectionChildrenMetadataAndTags() {
        let doc = """
        ## Series A
        - ⭐ Keep location #video <!-- meta --> ^blk1
        \t- Detail line 1
        \t- Detail line 2

        ## Series B
        - Other item #article
        """

        let parsed = TagPipelineParser.parse(text: doc, filePath: "/tmp/p.md", stages: stages, doneTitle: "Published", options: options)
        let first = parsed[0]

        guard case .success(let moved1) = TagPipelineParser.moveItem(
            in: doc,
            lineIndex: first.lineIndex,
            expectedRawLine: first.rawLine,
            toStageIndex: 1,
            toDone: false,
            stages: stages,
            doneTitle: "Published",
            options: options
        ) else {
            return XCTFail("Expected move to stage 1 to succeed")
        }

        XCTAssertEqual(
            moved1,
            """
            ## Series A
            - ⭐ Keep location #video #status/in-progress <!-- meta --> ^blk1
            \t- Detail line 1
            \t- Detail line 2

            ## Series B
            - Other item #article
            """
        )

        // Move to Done (in-place tag swap)
        let parsed2 = TagPipelineParser.parse(text: moved1, filePath: "/tmp/p.md", stages: stages, doneTitle: "Published", options: options)
        guard case .success(let movedDone) = TagPipelineParser.moveItem(
            in: moved1,
            lineIndex: parsed2[0].lineIndex,
            expectedRawLine: parsed2[0].rawLine,
            toStageIndex: nil,
            toDone: true,
            stages: stages,
            doneTitle: "Published",
            options: options
        ) else {
            return XCTFail("Expected move to done to succeed")
        }
        XCTAssertTrue(movedDone.contains("- ⭐ Keep location #video #status/Published <!-- meta --> ^blk1"))

        // Move back to stage 0 with omitFirstStageTag == true: tag removed cleanly, no double spaces
        let parsed3 = TagPipelineParser.parse(text: movedDone, filePath: "/tmp/p.md", stages: stages, doneTitle: "Published", options: options)
        guard case .success(let movedBack) = TagPipelineParser.moveItem(
            in: movedDone,
            lineIndex: parsed3[0].lineIndex,
            expectedRawLine: parsed3[0].rawLine,
            toStageIndex: 0,
            toDone: false,
            stages: stages,
            doneTitle: "Published",
            options: options
        ) else {
            return XCTFail("Expected move back to stage 0 to succeed")
        }
        XCTAssertEqual(movedBack, doc)
        XCTAssertEqual(parsed[0].stableKey, parsed2[0].stableKey)
        XCTAssertEqual(parsed2[0].stableKey, parsed3[0].stableKey)
        XCTAssertEqual(parsed[0].stableKey, "⭐ Keep location #video|Series A")
    }

    func testHeadingsModeStableKeyMatchesLegacyTitle() {
        let doc = "## Draft\n- Legacy Pin Title\n"
        let items = MarkdownPipelineParser.parse(text: doc, filePath: "/tmp/h.md", stages: stages, doneTitle: "Published")
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].stableKey, "Legacy Pin Title")
    }

    func testMoveItemRejectsStaleExpectedRawLine() {
        let doc = "## Workflow\n- Item A #status/in-progress\n"
        let result = TagPipelineParser.moveItem(
            in: doc,
            lineIndex: 1,
            expectedRawLine: "- Item A (changed elsewhere)",
            toStageIndex: 2,
            toDone: false,
            stages: stages,
            doneTitle: "Published",
            options: options
        )
        XCTAssertEqual(result, .failure(.lineChanged))
    }

    func testAppendOutlineTargetsSectionAndDeduplicatesCaptureTags() {
        let doc = """
        ## Series A
        - Existing A #video

        ## Series B
        - Existing B #article
        """

        guard case .success(let res) = TagPipelineParser.appendOutline(
            to: doc,
            rawText: "New video idea\n  - Sub note\nAlready tagged #VIDEO",
            targetSection: "Series B",
            defaultCaptureTags: ["#video"],
            stages: stages,
            doneTitle: "Published",
            options: options
        ) else {
            return XCTFail("Expected appendOutline to succeed")
        }

        XCTAssertEqual(res.addedCount, 2)
        XCTAssertTrue(res.updated.contains("- Existing B #article\n- New video idea #video\n\t- Sub note\n- Already tagged #VIDEO")
            || res.updated.contains("- Existing B #article\n- New video idea #video\n  - Sub note\n- Already tagged #VIDEO"))
        XCTAssertFalse(res.updated.contains("#VIDEO #video"))
    }

    func testAppendChildLineInheritsIndentAndGuardsConflict() {
        let docSpace = "## S\n- Parent\n  - Existing child\n- Next\n"
        guard case .success(let outSpace) = TagPipelineParser.appendChildLine(
            in: docSpace,
            lineIndex: 1,
            expectedRawLine: "- Parent",
            childText: "[[Linked Note]]"
        ) else {
            return XCTFail("Expected appendChildLine to succeed")
        }
        XCTAssertEqual(outSpace, "## S\n- Parent\n  - Existing child\n  - [[Linked Note]]\n- Next\n")

        let docTab = "## S\r\n- Parent\r\n- Next\r\n"
        guard case .success(let outTab) = TagPipelineParser.appendChildLine(
            in: docTab,
            lineIndex: 1,
            expectedRawLine: "- Parent",
            childText: "- Added beat"
        ) else {
            return XCTFail("Expected appendChildLine with CRLF to succeed")
        }
        XCTAssertEqual(outTab, "## S\r\n- Parent\r\n\t- Added beat\r\n- Next\r\n")

        let conflict = TagPipelineParser.appendChildLine(
            in: docTab,
            lineIndex: 1,
            expectedRawLine: "- Wrong line",
            childText: "Nope"
        )
        XCTAssertEqual(conflict, .failure(.lineChanged))
    }

    func testTagIgnoresCodeSpansWikiLinksAndURLs() {
        let doc = """
        ## Notes
        - Check `#status/recorded` and [[Note#status/in-progress]] and https://example.com/a#status/Published #video
        """
        let items = TagPipelineParser.parse(text: doc, filePath: "/tmp/t.md", stages: stages, doneTitle: "Published", options: options)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].stageIndex, 0)
        XCTAssertFalse(items[0].isDone)
        XCTAssertEqual(items[0].tags, ["#video"])
    }

    func testFuzzRoundTripPreservesItemCountAndCRLF() {
        var rng = SplitMix64(seed: 0x2026_1230)
        let poolTags = ["#video", "#article", "#deep-dive", "#short"]
        for _ in 0..<25 {
            var lines = ["## Alpha", "- First #video", "## Beta", "- Second #article"]
            let sep = (rng.next() % 2 == 0) ? "\r\n" : "\n"
            for i in 0..<6 {
                let tag = poolTags[Int(rng.next() % UInt64(poolTags.count))]
                let stageSuffix: String
                switch rng.next() % 4 {
                case 0: stageSuffix = ""
                case 1: stageSuffix = " #status/in-progress"
                case 2: stageSuffix = " #status/recorded"
                default: stageSuffix = " #status/Published"
                }
                lines.append("- Fuzz item \(i) \(tag)\(stageSuffix)")
            }
            var current = lines.joined(separator: sep) + sep
            let beforeCount = TagPipelineParser.parse(text: current, filePath: "/tmp/f.md", stages: stages, doneTitle: "Published", options: options).count

            for _ in 0..<6 {
                let parsed = TagPipelineParser.parse(text: current, filePath: "/tmp/f.md", stages: stages, doneTitle: "Published", options: options)
                guard !parsed.isEmpty else { break }
                let target = parsed[Int(rng.next() % UInt64(parsed.count))]
                let toDone = (rng.next() % 4 == 0)
                let destStage = toDone ? nil : Int(rng.next() % UInt64(stages.count))
                guard case .success(let updated) = TagPipelineParser.moveItem(
                    in: current,
                    lineIndex: target.lineIndex,
                    expectedRawLine: target.rawLine,
                    toStageIndex: destStage,
                    toDone: toDone,
                    stages: stages,
                    doneTitle: "Published",
                    options: options
                ) else {
                    return XCTFail("Fuzz moveItem unexpectedly failed")
                }
                current = updated
                XCTAssertEqual(current.contains("\r\n"), sep == "\r\n")
                let afterCount = TagPipelineParser.parse(text: current, filePath: "/tmp/f.md", stages: stages, doneTitle: "Published", options: options).count
                XCTAssertEqual(afterCount, beforeCount)
            }
        }
    }

    func testStripInlineTagsPreservesMeaningfulContentAndIgnoredSpans() {
        XCTAssertEqual(
            InlineTagScanner.stripInlineTags(from: "输入侧可以抄，输出侧怎么验？ #自媒体视频 #主题/其他 #选题/成稿中 ⭐"),
            "输入侧可以抄，输出侧怎么验？ ⭐"
        )
        XCTAssertEqual(
            InlineTagScanner.stripInlineTags(from: "保留 [[螺旋日程]] 与 `#not-a-tag` 和 https://example.com#anchor #自媒体视频"),
            "保留 [[螺旋日程]] 与 `#not-a-tag` 和 https://example.com#anchor"
        )
        XCTAssertEqual(
            InlineTagScanner.stripInlineTags(from: "#自媒体视频 #主题/其他"),
            "#自媒体视频 #主题/其他"
        )

        let item = MarkdownPipelineItem(
            id: "/tmp/p.md:1",
            filePath: "/tmp/p.md",
            lineIndex: 1,
            stageIndex: 1,
            isDone: false,
            title: "审美 Review Loop",
            rawTitle: "审美 [[Review Loop]] #自媒体视频 #主题/Agent工作台 #选题/成稿中",
            childLines: [],
            rawLine: "- 审美 [[Review Loop]] #自媒体视频 #主题/Agent工作台 #选题/成稿中"
        )
        XCTAssertEqual(item.displayTitleWithoutTags, "审美 [[Review Loop]]")
        XCTAssertEqual(item.plainTitleWithoutTags, "审美 Review Loop")
    }

    func testInitialMarkdownTemplateDiffersByMode() {
        let headingWithDone = MarkdownPipelineConfig.initialMarkdownTemplate(
            mode: .headings,
            stages: ["Draft", "Recorded"],
            doneTitle: "Published",
            showDone: true,
            defaultSectionTitle: "General"
        )
        XCTAssertEqual(headingWithDone, "## Draft\n\n## Recorded\n\n## Published\n")

        let headingNoDone = MarkdownPipelineConfig.initialMarkdownTemplate(
            mode: .headings,
            stages: ["Backlog", "Doing"],
            doneTitle: "Done",
            showDone: false,
            defaultSectionTitle: "General"
        )
        XCTAssertEqual(headingNoDone, "## Backlog\n\n## Doing\n")

        XCTAssertEqual(
            MarkdownPipelineConfig.initialMarkdownTemplate(
                mode: .tags,
                stages: ["Draft", "Recorded"],
                doneTitle: "Published",
                showDone: true,
                defaultSectionTitle: "常规"
            ),
            "## 常规\n"
        )
        XCTAssertEqual(
            MarkdownPipelineConfig.initialMarkdownTemplate(
                mode: .tags,
                stages: ["Draft"],
                doneTitle: "Done",
                showDone: true,
                defaultSectionTitle: "   "
            ),
            "## General\n"
        )
    }
}

private struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { self.state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
