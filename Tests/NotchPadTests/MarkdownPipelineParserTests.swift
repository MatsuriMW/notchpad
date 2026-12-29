import XCTest
@testable import NotchPadCore

final class MarkdownPipelineParserTests: XCTestCase {
    private let stages = [
        MarkdownPipelineStage(title: "Ideas", aliases: ["Content Ideas", "选题"]),
        MarkdownPipelineStage(title: "Ready to Film", aliases: ["待拍"]),
    ]

    func testParseStructuredStagesAliasesDoneAndIgnoresUnrelatedHeadings() {
        let doc = """
        ---
        title: Pipeline
        ---
        # Video Pipeline

        - Preamble idea

        ## Content Ideas
        - Draft one
          - detail line 1
          - detail line 2
        - [ ] Draft two

        ## Ready to Film
        * Script ready

        ## Filmed
        - Shipped video

        ## Unrelated Notes
        - Leave me alone
        """

        let items = MarkdownPipelineParser.parse(text: doc, filePath: "/tmp/ideas.md", stages: stages, doneTitle: "Filmed")
        XCTAssertEqual(items.count, 5)

        XCTAssertEqual(items[0].title, "Preamble idea")
        XCTAssertEqual(items[0].stageIndex, 0)
        XCTAssertFalse(items[0].isDone)

        XCTAssertEqual(items[1].title, "Draft one")
        XCTAssertEqual(items[1].stageIndex, 0)
        XCTAssertEqual(items[1].childLineCount, 2)

        XCTAssertEqual(items[2].title, "Draft two")
        XCTAssertEqual(items[2].stageIndex, 0)

        XCTAssertEqual(items[3].title, "Script ready")
        XCTAssertEqual(items[3].stageIndex, 1)

        XCTAssertEqual(items[4].title, "Shipped video")
        XCTAssertNil(items[4].stageIndex)
        XCTAssertTrue(items[4].isDone)
    }

    func testFlatCompatibilityModeParsesAndAppendsWithoutAddingHeading() {
        let doc = """
        - [ ] First flat idea
        - [x] Done flat idea
        """
        let parsed = MarkdownPipelineParser.parse(text: doc, filePath: "/tmp/flat.md", stages: stages, doneTitle: "Filmed")
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[0].stageIndex, 0)
        XCTAssertFalse(parsed[0].isDone)
        XCTAssertTrue(parsed[1].isDone)

        guard case .success(let appended) = MarkdownPipelineParser.appendItem(
            to: doc,
            title: "Second flat idea",
            stageIndex: 0,
            stages: stages,
            doneTitle: "Filmed"
        ) else { return XCTFail("Expected append success") }
        XCTAssertFalse(appended.contains("## Ideas"))
        XCTAssertTrue(appended.contains("- [ ] Second flat idea"))

        // Marking done in flat heading-less mode toggles checkbox in place
        guard case .success(let toggled) = MarkdownPipelineParser.moveItem(
            in: appended,
            lineIndex: parsed[0].lineIndex,
            expectedRawLine: parsed[0].rawLine,
            toStageIndex: nil,
            toDone: true,
            stages: stages,
            doneTitle: "Filmed"
        ) else { return XCTFail("Expected toggle done success") }
        XCTAssertFalse(toggled.contains("## Filmed"))
        XCTAssertTrue(toggled.contains("- [x] First flat idea"))
    }

    func testMoveBetweenStagesDoneRestoreAndPreserveChildren() {
        let doc = """
        ## Ideas
        - Video A
          - hook note
        - Video B

        ## Ready to Film
        - Video C
        """
        let initial = MarkdownPipelineParser.parse(text: doc, filePath: "/tmp/p.md", stages: stages, doneTitle: "Filmed")
        let videoA = initial[0]

        guard case .success(let movedToStage1) = MarkdownPipelineParser.moveItem(
            in: doc,
            lineIndex: videoA.lineIndex,
            expectedRawLine: videoA.rawLine,
            toStageIndex: 1,
            toDone: false,
            stages: stages,
            doneTitle: "Filmed"
        ) else { return XCTFail("Expected move to stage 1") }

        let afterMove = MarkdownPipelineParser.parse(text: movedToStage1, filePath: "/tmp/p.md", stages: stages, doneTitle: "Filmed")
        XCTAssertEqual(afterMove.filter { $0.stageIndex == 0 }.map(\.title), ["Video B"])
        let movedA = afterMove.first { $0.title == "Video A" }
        XCTAssertEqual(movedA?.stageIndex, 1)
        XCTAssertEqual(movedA?.childLineCount, 1)

        // Move to done (creates ## Filmed section)
        guard let movedItem = movedA,
              case .success(let movedToDone) = MarkdownPipelineParser.moveItem(
                in: movedToStage1,
                lineIndex: movedItem.lineIndex,
                expectedRawLine: movedItem.rawLine,
                toStageIndex: nil,
                toDone: true,
                stages: stages,
                doneTitle: "Filmed"
              ) else { return XCTFail("Expected move to done") }

        XCTAssertTrue(movedToDone.contains("## Filmed"))
        let afterDone = MarkdownPipelineParser.parse(text: movedToDone, filePath: "/tmp/p.md", stages: stages, doneTitle: "Filmed")
        let doneA = afterDone.first { $0.title == "Video A" }
        XCTAssertTrue(doneA?.isDone == true)
        XCTAssertEqual(doneA?.childLineCount, 1)

        // Restore back to stage 1
        guard let doneItem = doneA,
              case .success(let restored) = MarkdownPipelineParser.moveItem(
                in: movedToDone,
                lineIndex: doneItem.lineIndex,
                expectedRawLine: doneItem.rawLine,
                toStageIndex: 1,
                toDone: false,
                stages: stages,
                doneTitle: "Filmed"
              ) else { return XCTFail("Expected restore") }
        let afterRestore = MarkdownPipelineParser.parse(text: restored, filePath: "/tmp/p.md", stages: stages, doneTitle: "Filmed")
        XCTAssertEqual(afterRestore.first { $0.title == "Video A" }?.stageIndex, 1)
        XCTAssertFalse(afterRestore.first { $0.title == "Video A" }?.isDone ?? true)
    }

    func testUpdateTitleDeleteCRLFAndLineChangedGuard() {
        let doc = "## Ideas\r\n- [ ] Old title <!-- keep --> ^blk1\r\n  - child\r\n- [ ] Second\r\n"
        let items = MarkdownPipelineParser.parse(text: doc, filePath: "/tmp/crlf.md", stages: stages, doneTitle: "Filmed")
        XCTAssertEqual(items.count, 2)

        guard case .success(let renamed) = MarkdownPipelineParser.updateTitle(
            in: doc,
            lineIndex: items[0].lineIndex,
            expectedRawLine: items[0].rawLine,
            newTitle: "New title"
        ) else { return XCTFail("Expected rename success") }
        XCTAssertTrue(renamed.contains("\r\n"))
        XCTAssertTrue(renamed.contains("- [ ] New title <!-- keep --> ^blk1\r\n"))

        // Stale rawLine must fail with .lineChanged
        let stale = MarkdownPipelineParser.updateTitle(
            in: renamed,
            lineIndex: items[0].lineIndex,
            expectedRawLine: items[0].rawLine,
            newTitle: "Should fail"
        )
        XCTAssertEqual(stale, .failure(.lineChanged))

        // Delete removes item and its contiguous child line
        let updatedItems = MarkdownPipelineParser.parse(text: renamed, filePath: "/tmp/crlf.md", stages: stages, doneTitle: "Filmed")
        guard case .success(let deleted) = MarkdownPipelineParser.deleteItem(
            in: renamed,
            lineIndex: updatedItems[0].lineIndex,
            expectedRawLine: updatedItems[0].rawLine
        ) else { return XCTFail("Expected delete success") }
        XCTAssertFalse(deleted.contains("New title"))
        XCTAssertFalse(deleted.contains("child"))
        XCTAssertTrue(deleted.contains("- [ ] Second"))
    }

    func testDeleteItemRespectsSectionBoundary() {
        let doc = """
        ## Ideas
          - Indented item
        ## Ready to Film
        - Keep me
        """
        let lines = doc.components(separatedBy: "\n")
        guard case .success(let deleted) = MarkdownPipelineParser.deleteItem(
            in: doc,
            lineIndex: 1,
            expectedRawLine: lines[1],
            stages: stages,
            doneTitle: "Filmed"
        ) else { return XCTFail("Expected delete success") }
        XCTAssertFalse(deleted.contains("Indented item"))
        XCTAssertTrue(deleted.contains("## Ready to Film"))
        XCTAssertTrue(deleted.contains("- Keep me"))
    }

    func testAppendOutlineMultiLineCheckboxesFlatAndFullOutlineText() {
        let doc = """
        ## Ideas
        - [ ] Existing idea
        """
        let rawOutline = """
        新灵感 [[review loop]]
        \t第一点论据
        \t- 第二点论据
        另一个平级灵感
        """
        guard case .success(let res) = MarkdownPipelineParser.appendOutline(
            to: doc,
            rawText: rawOutline,
            stageIndex: 0,
            stages: stages,
            doneTitle: "Filmed"
        ) else { return XCTFail("Expected appendOutline success") }

        XCTAssertEqual(res.addedCount, 2)
        XCTAssertTrue(res.updated.contains("- [ ] 新灵感 [[review loop]]"))
        XCTAssertTrue(res.updated.contains("\t- 第一点论据"))
        XCTAssertTrue(res.updated.contains("\t- 第二点论据"))
        XCTAssertTrue(res.updated.contains("- [ ] 另一个平级灵感"))

        let parsed = MarkdownPipelineParser.parse(text: res.updated, filePath: "/tmp/ideas.md", stages: stages, doneTitle: "Filmed")
        guard let added = parsed.first(where: { $0.title.contains("新灵感") }) else {
            return XCTFail("Missing appended outline item")
        }
        XCTAssertEqual(added.childLineCount, 2)
        XCTAssertTrue(added.fullOutlineText.contains("第一点论据"))
        XCTAssertTrue(added.fullOutlineText.contains("第二点论据"))

        // Flat bullet file without headings appends without injecting ## Ideas
        let flat = "- First item\r\n"
        guard case .success(let flatRes) = MarkdownPipelineParser.appendOutline(
            to: flat,
            rawText: "Second\n\tChild",
            stageIndex: 0,
            stages: stages,
            doneTitle: "Filmed"
        ) else { return XCTFail("Expected flat appendOutline success") }
        XCTAssertFalse(flatRes.updated.contains("## Ideas"))
        XCTAssertTrue(flatRes.updated.contains("\r\n"))
        XCTAssertEqual(flatRes.addedCount, 1)

        // Empty / whitespace input is rejected
        XCTAssertEqual(
            MarkdownPipelineParser.appendOutline(to: doc, rawText: "   \n\t  ", stageIndex: 0, stages: stages, doneTitle: "Filmed").map(\.addedCount),
            .failure(.emptyTitle)
        )
    }
}
