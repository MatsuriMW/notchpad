import XCTest
@testable import NotchPadCore

final class AppleNotesOutlineCodecTests: XCTestCase {
    func testEncodeAndDecodeRoundTripPreservesMultiLevelOutlineAndEscapesHTML() {
        let title = "2026-12-29"
        let markdown = """
        - TODO [#A] Root <alpha> & "beta"
        \t- Child one
        \t\t- Grandchild
        - DOING Active task
        - PAUSED Hold task
        """
        let html = AppleNotesOutlineCodec.encodeHTML(title: title, markdownBody: markdown)
        XCTAssertTrue(html.hasPrefix("<div><b>2026-12-29</b></div>"))
        XCTAssertTrue(html.contains("&lt;alpha&gt; &amp;"))
        XCTAssertTrue(html.contains("<div>&nbsp;&nbsp;&nbsp;&nbsp;- Child one</div>"))
        XCTAssertTrue(html.contains("<div>&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;- Grandchild</div>"))

        // Simulate Apple Notes plaintext() returning title + NBSP-indented lines
        let simulatedPlaintext = [
            "2026-12-29",
            "- TODO [#A] Root <alpha> & \"beta\"",
            "\u{00A0}\u{00A0}\u{00A0}\u{00A0}- Child one",
            "\u{00A0}\u{00A0}\u{00A0}\u{00A0}\u{00A0}\u{00A0}\u{00A0}\u{00A0}- Grandchild",
            "- DOING Active task",
            "- PAUSED Hold task",
            "",
        ].joined(separator: "\n")

        let decoded = AppleNotesOutlineCodec.decodePlaintextToMarkdown(plaintext: simulatedPlaintext, expectedTitle: title)
        let parsed = ObsidianTaskParser.parse(
            text: decoded,
            filePath: AppleNotesOutlineCodec.noteVirtualPath(folder: "NotchPad", dayKey: title),
            day: Date(timeIntervalSince1970: 1_798_000_000),
            dayKey: title,
            origin: .appleNotes
        )

        XCTAssertEqual(parsed.count, 3)
        XCTAssertEqual(parsed[0].origin, .appleNotes)
        XCTAssertEqual(parsed[0].priority, .a)
        XCTAssertEqual(parsed[0].childLines, ["\t- Child one", "\t\t- Grandchild"])
        XCTAssertTrue(parsed[0].isInTodoLane())
        XCTAssertTrue(parsed[1].isInDoingLane())
        XCTAssertFalse(parsed[1].isInTodoLane())
        XCTAssertTrue(parsed[2].isInDoingLane())
        XCTAssertFalse(parsed[2].isInTodoLane())

        let tree = OutlineTreeBuilder.buildTree(from: parsed[0].childLines)
        XCTAssertEqual(tree.count, 1)
        XCTAssertEqual(tree[0].descendantCount, 1)
        XCTAssertEqual(tree[0].children[0].text, "Grandchild")
    }

    func testVirtualPathAndToggleRoundTrip() {
        let path = AppleNotesOutlineCodec.noteVirtualPath(folder: "My Tasks", dayKey: "2026-12-29")
        XCTAssertEqual(path, "notes://My Tasks/2026-12-29")

        let plain = "2026-12-29\n- TODO 买牛奶\n"
        let md = AppleNotesOutlineCodec.decodePlaintextToMarkdown(plaintext: plain, expectedTitle: "2026-12-29")
        guard case .success(let toggled) = ObsidianTaskParser.toggleLine(
            in: md,
            lineIndex: 0,
            expectedRawLine: "- TODO 买牛奶",
            toDone: true
        ) else {
            return XCTFail("Expected toggleLine success")
        }
        XCTAssertEqual(toggled.updatedLine, "- DONE 买牛奶")
    }

    func testDecodeStripsBlankSpacerLinesAfterTitle() {
        let plain = "2026-12-29\n\n\u{00A0}\n- TODO 第一条\n\t- 子项\n"
        let md = AppleNotesOutlineCodec.decodePlaintextToMarkdown(plaintext: plain, expectedTitle: "2026-12-29")
        XCTAssertEqual(md, "- TODO 第一条\n\t- 子项\n")
        let parsed = ObsidianTaskParser.parse(
            text: md,
            filePath: "notes://NotchPad/2026-12-29",
            day: Date(timeIntervalSince1970: 1_798_000_000),
            dayKey: "2026-12-29",
            origin: .appleNotes
        )
        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed[0].lineIndex, 0)
        XCTAssertEqual(parsed[0].childLines, ["\t- 子项"])
    }
}
