import XCTest
@testable import NotchPadCore

final class OutlinePasteNormalizerTests: XCTestCase {
    func testPlainTextTwoThreeFourSpaceAndTabHierarchiesNormalizeToTabs() {
        let twoSpace = """
        - Root A
          - Child A1
            - Grandchild A1a
          - Child A2
        - Root B
        """
        XCTAssertTrue(OutlinePasteNormalizer.hasExplicitMultiLevelIndent(twoSpace))
        XCTAssertEqual(
            OutlinePasteNormalizer.normalizePlainTextList(twoSpace),
            "- Root A\n\t- Child A1\n\t\t- Grandchild A1a\n\t- Child A2\n- Root B"
        )

        // CommonMark ordered list uses 3-space child indent
        let orderedThreeSpace = """
        1. First
           - Sub bullet
           1. Nested ordered
        2. Second
        """
        XCTAssertEqual(
            OutlinePasteNormalizer.normalizePlainTextList(orderedThreeSpace),
            "1. First\n\t- Sub bullet\n\t1. Nested ordered\n2. Second"
        )

        // Mixed Unicode bullets, NBSP, full-width spaces, Chinese ordered, and checkboxes
        let mixed = """
        • 顶层任务
        \u{00A0}\u{00A0}◦ [ ] 待办子项
        \u{3000}\u{3000}1、第一步
        \u{3000}\u{3000}（2）第二步
        ▪ [x] 已完成子项
        """
        XCTAssertEqual(
            OutlinePasteNormalizer.normalizePlainTextList(mixed),
            "- 顶层任务\n\t- [ ] 待办子项\n\t\t1. 第一步\n\t\t2. 第二步\n- [x] 已完成子项"
        )
    }

    func testCollapsesBlankLinesInsideLoosePastedList() {
        let loose = """
        - Parent

          - Child 1

            - Leaf

          - Child 2
        """
        XCTAssertEqual(
            OutlinePasteNormalizer.normalizePlainTextList(loose),
            "- Parent\n\t- Child 1\n\t\t- Leaf\n\t- Child 2"
        )
    }

    func testNonListAndSingleLineReturnNil() {
        XCTAssertNil(OutlinePasteNormalizer.normalizePlainTextList("Just a normal sentence"))
        XCTAssertNil(OutlinePasteNormalizer.normalizePlainTextList("First line\nSecond line"))
        XCTAssertNil(OutlinePasteNormalizer.normalizePlainTextList("A. Lone prose sentence"))
    }

    func testHTMLNestedUnorderedAndOrderedList() {
        let html = """
        <html><head><style>li { color: red; }</style></head><body>
        <ul>
          <li>Parent &amp; <code>Core</code>
            <ol>
              <li>Step one with <a href="https://example.com/docs">Docs</a></li>
              <li>Step two</li>
            </ol>
          </li>
          <li>Second top</li>
        </ul>
        </body></html>
        """
        XCTAssertEqual(
            OutlinePasteNormalizer.normalizeHTMLList(html),
            "- Parent & `Core`\n\t1. Step one with [Docs](https://example.com/docs)\n\t2. Step two\n- Second top"
        )
        XCTAssertNil(OutlinePasteNormalizer.normalizeHTMLList("<p>No list here</p>"))
    }

    func testHTMLEntitiesDoNotDoubleDecodeOrDropEscapedAngles() {
        let html = """
        <ul>
          <li>use &lt;T&gt; for generics</li>
          <li>literal &amp;lt;tag&amp;gt; and &amp;#39;q&amp;#39;</li>
        </ul>
        """
        XCTAssertEqual(
            OutlinePasteNormalizer.normalizeHTMLList(html),
            "- use <T> for generics\n- literal &lt;tag&gt; and &#39;q&#39;"
        )
    }

    func testTopLevelLetteredListAndPartialTabStrip() {
        let letters = "A. First\nB. Second"
        XCTAssertEqual(
            OutlinePasteNormalizer.normalizePlainTextList(letters),
            "A. First\nB. Second"
        )
        XCTAssertEqual(OutlinePasteNormalizer.stripVisualIndent("\t- x", columns: 2), "  - x")
    }

    func testNormalizeRichParagraphsAndCaretContext() {
        let paras = [
            PasteRichParagraph(depth: 1, ordered: true, ordinal: 1, text: "First"),
            PasteRichParagraph(depth: 2, ordered: false, text: "Sub"),
            PasteRichParagraph(depth: 1, ordered: true, ordinal: 2, text: "Second"),
        ]
        XCTAssertEqual(
            OutlinePasteNormalizer.normalizeRichParagraphs(paras, baseIndent: "\t"),
            "\t1. First\n\t\t- Sub\n\t2. Second"
        )

        let existing = "Parent\n\t- "
        let ctx = OutlinePasteNormalizer.caretContext(in: existing, selection: NSRange(location: (existing as NSString).length, length: 0))
        XCTAssertEqual(ctx.baseIndent, "\t")
        XCTAssertEqual(ctx.replaceRange, NSRange(location: 7, length: 3))
    }

    func testEndToEndPasteFormatParseAndTreeFoldHierarchy() {
        let rawPaste = """
        1. Plan release
           - Verify core tests
             1. Tag parser
             2. Paste normalizer
           - Inspect snapshots
        2. Ship update
        """
        guard let normalized = OutlinePasteNormalizer.normalizePlainTextList(rawPaste) else {
            return XCTFail("Expected normalized list")
        }
        let formatted = OutlineMarkdownFormatter.formatOutlineLines("Release Checklist\n\t" + normalized.replacingOccurrences(of: "\n", with: "\n\t"), defaultKeyword: "TODO")
        let markdown = formatted.joined(separator: "\n") + "\n"

        let parsed = ObsidianTaskParser.parse(text: markdown, filePath: "/tmp/2026_12_30.md", day: Date(), dayKey: "2026-12-30")
        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed[0].title, "Release Checklist")

        let tree = OutlineTreeBuilder.buildTree(from: parsed[0].childLines)
        XCTAssertEqual(tree.count, 2)
        XCTAssertEqual(tree[0].orderedMarker, "1.")
        XCTAssertEqual(tree[0].text, "Plan release")
        XCTAssertTrue(tree[0].hasChildren)
        XCTAssertEqual(tree[0].children.count, 2)
        XCTAssertNil(tree[0].children[0].orderedMarker)
        XCTAssertEqual(tree[0].children[0].children.map(\.orderedMarker), ["1.", "2."])
        XCTAssertEqual(tree[1].orderedMarker, "2.")
    }
}
