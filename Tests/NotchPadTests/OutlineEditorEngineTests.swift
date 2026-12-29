import XCTest
@testable import NotchPadCore

final class OutlineEditorEngineTests: XCTestCase {
    func testCollapseSoftBreaksJoinsWideAndLatinProperly() {
        let cjk = "第一行\n\u{200B}  第二行"
        XCTAssertEqual(OutlineEditorEngine.collapseSoftBreaks(cjk), "第一行第二行")

        let latin = "hello\n\u{200B}  world"
        XCTAssertEqual(OutlineEditorEngine.collapseSoftBreaks(latin), "hello world")

        let hardBreak = "第一条\n第二条\r\n第三条"
        XCTAssertEqual(OutlineEditorEngine.collapseSoftBreaks(hardBreak), "第一条\n第二条\n第三条")

        // Leading soft break must not inject a stray leading space.
        XCTAssertEqual(OutlineEditorEngine.collapseSoftBreaks("\n\u{200B}  hello"), "hello")
        XCTAssertEqual(OutlineEditorEngine.collapseSoftBreaks("line1\n\n\u{200B}  hello"), "line1\nhello")
    }

    func testSoftBreakAtomicDelete() {
        for token in ["\n\u{200B}  ", "\n\u{200B} ", "\n\u{200B}"] {
            let text = "abc" + token
            let sel = NSRange(location: (text as NSString).length, length: 0)
            let edit = OutlineEditorEngine.softBreakDeleteEdit(in: text, selection: sel)
            XCTAssertNotNil(edit)
            let updated = (text as NSString).replacingCharacters(in: edit!.replaceRange, with: edit!.replacement)
            XCTAssertEqual(updated, "abc")
            XCTAssertEqual(edit!.newSelection, NSRange(location: 3, length: 0))
        }
        XCTAssertNil(OutlineEditorEngine.softBreakDeleteEdit(in: "abc\ndef", selection: NSRange(location: 7, length: 0)))
    }

    func testPairWrapAndDoubleBracketUpgrade() {
        // ASCII bracket -> double bracket
        let e1 = OutlineEditorEngine.pairWrapEdit(in: "hello", selection: NSRange(location: 0, length: 5), insertedChar: "[")
        XCTAssertEqual(e1?.replacement, "[hello]")
        XCTAssertEqual(e1?.newSelection, NSRange(location: 1, length: 5))

        let e2 = OutlineEditorEngine.pairWrapEdit(in: "[hello]", selection: NSRange(location: 1, length: 5), insertedChar: "[")
        XCTAssertEqual(e2?.replaceRange, NSRange(location: 0, length: 7))
        XCTAssertEqual(e2?.replacement, "[[hello]]")
        XCTAssertEqual(e2?.newSelection, NSRange(location: 2, length: 5))

        // CJK bracket -> double bracket
        let e3 = OutlineEditorEngine.pairWrapEdit(in: "文字", selection: NSRange(location: 0, length: 2), insertedChar: "【")
        XCTAssertEqual(e3?.replacement, "【文字】")
        let e4 = OutlineEditorEngine.pairWrapEdit(in: "【文字】", selection: NSRange(location: 1, length: 2), insertedChar: "【")
        XCTAssertEqual(e4?.replacement, "[[文字]]")

        // Closing delimiter wraps with opening partner
        let e5 = OutlineEditorEngine.pairWrapEdit(in: "word", selection: NSRange(location: 0, length: 4), insertedChar: ")")
        XCTAssertEqual(e5?.replacement, "(word)")
        XCTAssertEqual(e5?.newSelection, NSRange(location: 1, length: 4))

        // CJK smart quote
        let e6 = OutlineEditorEngine.pairWrapEdit(in: "引用", selection: NSRange(location: 0, length: 2), insertedChar: "“")
        XCTAssertEqual(e6?.replacement, "“引用”")
    }

    func testOutlineReturnContinuesIndentAndOutdentsEmptyIndentedLine() {
        // Top-level line returns nil (use default newline)
        XCTAssertNil(OutlineEditorEngine.outlineReturnEdit(in: "top item", selection: NSRange(location: 8, length: 0)))

        // Non-empty indented line continues same indent
        let text = "parent\n\tchild"
        let e1 = OutlineEditorEngine.outlineReturnEdit(in: text, selection: NSRange(location: (text as NSString).length, length: 0))
        XCTAssertEqual(e1?.replacement, "\n\t")

        // Caret before leading indent must not double-indent the existing line.
        XCTAssertNil(OutlineEditorEngine.outlineReturnEdit(in: "\t- task", selection: NSRange(location: 0, length: 0)))

        // Empty indented line outdents one level
        let blankIndented = "parent\n\t\t"
        let e2 = OutlineEditorEngine.outlineReturnEdit(in: blankIndented, selection: NSRange(location: (blankIndented as NSString).length, length: 0))
        XCTAssertEqual(e2?.replacement, "\t")
        let out = (blankIndented as NSString).replacingCharacters(in: e2!.replaceRange, with: e2!.replacement)
        XCTAssertEqual(out, "parent\n\t")
    }

    func testIndentAndOutdentLines() {
        // Empty caret indent inserts tab
        let e0 = OutlineEditorEngine.indentLinesEdit(in: "abc", selection: NSRange(location: 0, length: 0), outdent: false)
        XCTAssertEqual(e0?.replacement, "\t")

        // Multi-line indent
        let multi = "a\nb\nc"
        let e1 = OutlineEditorEngine.indentLinesEdit(in: multi, selection: NSRange(location: 0, length: 5), outdent: false)
        XCTAssertEqual(e1?.replacement, "\ta\n\tb\n\tc")
        XCTAssertEqual(e1?.newSelection, NSRange(location: 1, length: 7))

        // Multi-line outdent (handles both \t and up to 4 spaces)
        let indented = "\ta\n    b\n  c"
        let e2 = OutlineEditorEngine.indentLinesEdit(in: indented, selection: NSRange(location: 1, length: 10), outdent: true)
        XCTAssertEqual(e2?.replacement, "a\nb\nc")
    }

    func testFormatOutlineLinesAndSingleLineRemindersNormalization() {
        let raw = """
        完善 [[刘海记]] 的大纲录入
        \t子项一
        \t- 已有横线子项
        - TOREVIEW 检查 [[PR]]\n\u{200B}  补充说明
            四空格缩进子项
        """
        let lines = OutlineMarkdownFormatter.formatOutlineLines(raw, defaultKeyword: "TODO", priority: .a)
        XCTAssertEqual(lines, [
            "- TODO [#A] 完善 [[刘海记]] 的大纲录入",
            "\t- 子项一",
            "\t- 已有横线子项",
            "- TOREVIEW [#A] 检查 [[PR]]补充说明",
            "\t- 四空格缩进子项",
        ])

        let plain = OutlineMarkdownFormatter.normalizeSingleLineSubmission("买牛奶\n\u{200B}  低脂\n- 取快递")
        XCTAssertEqual(plain, "买牛奶低脂 / 取快递")

        // Bare markers/priorities must not emit empty diary tasks.
        XCTAssertEqual(OutlineMarkdownFormatter.formatOutlineLines("TODO", defaultKeyword: "TODO", priority: .a), [])
        XCTAssertEqual(OutlineMarkdownFormatter.formatOutlineLines("[ ]", defaultKeyword: "TODO", priority: .a), [])
        XCTAssertEqual(OutlineMarkdownFormatter.formatOutlineLines("- [ ] [#A]", defaultKeyword: "TODO", priority: .b), [])

        // Avoid duplicate priority tokens when body already starts with [#A].
        XCTAssertEqual(
            OutlineMarkdownFormatter.formatOutlineLines("[#A] Buy milk", defaultKeyword: "TODO", priority: .b),
            ["- TODO [#A] Buy milk"]
        )

        // Pasted sibling lines sharing leading indent remain top-level siblings.
        XCTAssertEqual(
            OutlineMarkdownFormatter.formatOutlineLines("\tTask A\n\tTask B", defaultKeyword: "TODO"),
            ["- TODO Task A", "- TODO Task B"]
        )
    }

    func testDisplayChildLinesComputesRelativeDepthAndCleansBullets() {
        let raw = [
            "\t- 一级子项 [[笔记]] ^blk-1",
            "\t\t- 二级子项 <!-- comment -->",
            "\t- 另一个一级子项",
            "   ",
        ]
        let display = OutlineMarkdownFormatter.displayChildLines(raw)
        XCTAssertEqual(display.count, 3)
        XCTAssertEqual(display[0].depth, 0)
        XCTAssertEqual(display[0].text, "一级子项 [[笔记]]")
        XCTAssertEqual(display[1].depth, 2) // tab = 4 visual spaces -> 4 / 2 = 2
        XCTAssertEqual(display[1].text, "二级子项")
        XCTAssertEqual(display[2].depth, 0)
        XCTAssertEqual(display[2].text, "另一个一级子项")
    }

    func testIsLongSingleBlockCountsWeightedWidthNewlinesAndWikiLinks() {
        XCTAssertFalse(OutlineMarkdownFormatter.isLongSingleBlock(""))
        XCTAssertFalse(OutlineMarkdownFormatter.isLongSingleBlock("短任务标题"))
        XCTAssertTrue(OutlineMarkdownFormatter.isLongSingleBlock("第一行\n第二行"))

        let longCJK = String(repeating: "汉", count: 44) // 44 * 2 = 88 >= 86
        XCTAssertTrue(OutlineMarkdownFormatter.isLongSingleBlock(longCJK))

        // Long WikiLink target hidden behind short alias should measure display text width
        let aliased = "检查 [[a-very-long-internal-note-name-that-would-otherwise-exceed-threshold-easily|短别名]] 完成"
        XCTAssertFalse(OutlineMarkdownFormatter.isLongSingleBlock(aliased))

        // Long Markdown link URL hidden behind short label should measure visible label width
        let mdLink = "对照 [HIG 排版指南](https://developer.apple.com/design/human-interface-guidelines/typography) 调整 Theme.swift:18 与 SPEC.md"
        XCTAssertFalse(OutlineMarkdownFormatter.isLongSingleBlock(mdLink))
    }

    func testShiftReturnBulletWorkflowAndSiblingContinuation() {
        // Empty document first line seeds "- "
        let seed = OutlineEditorEngine.shiftReturnBulletEdit(in: "", selection: NSRange(location: 0, length: 0))
        XCTAssertEqual(seed?.replacement, "- ")
        XCTAssertEqual(seed?.newSelection, NSRange(location: 2, length: 0))

        // Top-level plain line starts an indented unordered child bullet
        let top = "准备发版 v1.16"
        let childEdit = OutlineEditorEngine.shiftReturnBulletEdit(
            in: top,
            selection: NSRange(location: (top as NSString).length, length: 0),
            indentChildFromTopLevel: true
        )
        XCTAssertEqual(childEdit?.replacement, "\n\t- ")
        let withChild = (top as NSString).replacingCharacters(in: childEdit!.replaceRange, with: childEdit!.replacement)
        XCTAssertEqual(withChild, "准备发版 v1.16\n\t- ")

        // Single-line mode with indentChildFromTopLevel=false starts flat "- "
        let flatEdit = OutlineEditorEngine.shiftReturnBulletEdit(
            in: top,
            selection: NSRange(location: (top as NSString).length, length: 0),
            indentChildFromTopLevel: false
        )
        XCTAssertEqual(flatEdit?.replacement, "\n- ")

        // Inside an existing child bullet, Shift+Return continues a sibling bullet at the same level
        let childLine = "准备发版 v1.16\n\t- 子项一"
        let sibEdit = OutlineEditorEngine.shiftReturnBulletEdit(
            in: childLine,
            selection: NSRange(location: (childLine as NSString).length, length: 0),
            indentChildFromTopLevel: true
        )
        XCTAssertEqual(sibEdit?.replacement, "\n\t- ")

        // Splitting in the middle of a bullet preserves both sides
        let midLine = "\t- hello world"
        let midEdit = OutlineEditorEngine.shiftReturnBulletEdit(in: midLine, selection: NSRange(location: 8, length: 0))
        let midResult = (midLine as NSString).replacingCharacters(in: midEdit!.replaceRange, with: midEdit!.replacement)
        XCTAssertEqual(midResult, "\t- hello\n\t-  world")

        // Empty bullet outdents one level or exits list
        let nestedEmpty = "parent\n\t\t- "
        let outEdit = OutlineEditorEngine.shiftReturnBulletEdit(
            in: nestedEmpty,
            selection: NSRange(location: (nestedEmpty as NSString).length, length: 0)
        )
        XCTAssertEqual((nestedEmpty as NSString).replacingCharacters(in: outEdit!.replaceRange, with: outEdit!.replacement), "parent\n\t- ")

        let levelOneEmpty = "parent\n\t- "
        let exitEdit = OutlineEditorEngine.shiftReturnBulletEdit(
            in: levelOneEmpty,
            selection: NSRange(location: (levelOneEmpty as NSString).length, length: 0)
        )
        XCTAssertEqual((levelOneEmpty as NSString).replacingCharacters(in: exitEdit!.replaceRange, with: exitEdit!.replacement), "parent\n")
    }

    func testReturnTabAndBackspaceOnBulletLines() {
        // Plain Return on non-empty bullet continues sibling bullet
        let bullet = "\t- 子项一"
        let ret = OutlineEditorEngine.outlineReturnEdit(in: bullet, selection: NSRange(location: (bullet as NSString).length, length: 0))
        XCTAssertEqual(ret?.replacement, "\n\t- ")

        // Plain Return on empty nested bullet outdents; level-1 exits
        let emptyNested = "\t\t- "
        let retOut = OutlineEditorEngine.outlineReturnEdit(in: emptyNested, selection: NSRange(location: (emptyNested as NSString).length, length: 0))
        XCTAssertEqual((emptyNested as NSString).replacingCharacters(in: retOut!.replaceRange, with: retOut!.replacement), "\t- ")

        let emptyL1 = "\t- "
        let retExit = OutlineEditorEngine.outlineReturnEdit(in: emptyL1, selection: NSRange(location: (emptyL1 as NSString).length, length: 0))
        XCTAssertEqual((emptyL1 as NSString).replacingCharacters(in: retExit!.replaceRange, with: retExit!.replacement), "")

        // Tab with single caret on a bullet line indents the whole line instead of inserting literal tab after "- "
        let tabBullet = "\t- 子项"
        let tabEdit = OutlineEditorEngine.indentLinesEdit(in: tabBullet, selection: NSRange(location: (tabBullet as NSString).length, length: 0), outdent: false)
        XCTAssertEqual((tabBullet as NSString).replacingCharacters(in: tabEdit!.replaceRange, with: tabEdit!.replacement), "\t\t- 子项")
        XCTAssertTrue(OutlineEditorEngine.isUnorderedBulletLine(in: tabBullet, at: 3))
        XCTAssertFalse(OutlineEditorEngine.isUnorderedBulletLine(in: "plain text", at: 3))

        // Backspace at end of empty bullet prefix outdents or clears
        let bsNested = "\t\t- "
        let bs1 = OutlineEditorEngine.bulletBackspaceEdit(in: bsNested, selection: NSRange(location: (bsNested as NSString).length, length: 0))
        XCTAssertEqual((bsNested as NSString).replacingCharacters(in: bs1!.replaceRange, with: bs1!.replacement), "\t- ")

        let bsL1 = "\t- "
        let bs2 = OutlineEditorEngine.bulletBackspaceEdit(in: bsL1, selection: NSRange(location: (bsL1 as NSString).length, length: 0))
        XCTAssertEqual((bsL1 as NSString).replacingCharacters(in: bs2!.replaceRange, with: bs2!.replacement), "")

        let bsTop = "- "
        let bs3 = OutlineEditorEngine.bulletBackspaceEdit(in: bsTop, selection: NSRange(location: 2, length: 0))
        XCTAssertEqual((bsTop as NSString).replacingCharacters(in: bs3!.replaceRange, with: bs3!.replacement), "")

        // Backspace right after "- " on a non-empty line strips only the marker
        let bsWithText = "\t- foo"
        let bs4 = OutlineEditorEngine.bulletBackspaceEdit(in: bsWithText, selection: NSRange(location: 3, length: 0))
        XCTAssertEqual((bsWithText as NSString).replacingCharacters(in: bs4!.replaceRange, with: bs4!.replacement), "\tfoo")
        XCTAssertEqual(bs4?.newSelection, NSRange(location: 1, length: 0))
    }

    func testFormatterSkipsBareUnorderedBulletPlaceholders() {
        let raw = "主任务\n\t- 子项一\n\t- \n\t*\n-"
        XCTAssertEqual(
            OutlineMarkdownFormatter.formatOutlineLines(raw, defaultKeyword: "TODO"),
            ["- TODO 主任务", "\t- 子项一"]
        )
        XCTAssertEqual(
            OutlineMarkdownFormatter.normalizeSingleLineSubmission("买牛奶\n- \n\t- 取快递\n*"),
            "买牛奶 / 取快递"
        )
        XCTAssertFalse(OutlineMarkdownFormatter.hasMeaningfulContent("- \n\t*  \n+"))
        XCTAssertTrue(OutlineMarkdownFormatter.hasMeaningfulContent("\t- 正文"))
    }

    func testShiftReturnWithSelectionOverPrefixReplacesSelection() {
        let bullet = "\t- task"
        let fullBulletEdit = OutlineEditorEngine.shiftReturnBulletEdit(
            in: bullet,
            selection: NSRange(location: 0, length: (bullet as NSString).length)
        )
        XCTAssertEqual(
            (bullet as NSString).replacingCharacters(in: fullBulletEdit!.replaceRange, with: fullBulletEdit!.replacement),
            "\n\t- "
        )

        let partial = "\t- task"
        let crossPrefixEdit = OutlineEditorEngine.shiftReturnBulletEdit(
            in: partial,
            selection: NSRange(location: 1, length: 4) // "- ta"
        )
        XCTAssertEqual(
            (partial as NSString).replacingCharacters(in: crossPrefixEdit!.replaceRange, with: crossPrefixEdit!.replacement),
            "\t\n\t- sk"
        )

        let plainIndented = "\tplain"
        let fullPlainEdit = OutlineEditorEngine.shiftReturnBulletEdit(
            in: plainIndented,
            selection: NSRange(location: 0, length: (plainIndented as NSString).length)
        )
        XCTAssertEqual(
            (plainIndented as NSString).replacingCharacters(in: fullPlainEdit!.replaceRange, with: fullPlainEdit!.replacement),
            "\n\t- "
        )
    }

    func testBackspaceOnEmptyBulletWithTrailingSpacesOutdentsOrClears() {
        let l1Trailing = "\t-  "
        let bs1 = OutlineEditorEngine.bulletBackspaceEdit(in: l1Trailing, selection: NSRange(location: 3, length: 0))
        XCTAssertEqual(
            (l1Trailing as NSString).replacingCharacters(in: bs1!.replaceRange, with: bs1!.replacement),
            ""
        )
        XCTAssertEqual(bs1?.newSelection, NSRange(location: 0, length: 0))

        let l2Trailing = "\t\t-  "
        let bs2 = OutlineEditorEngine.bulletBackspaceEdit(in: l2Trailing, selection: NSRange(location: 4, length: 0))
        XCTAssertEqual(
            (l2Trailing as NSString).replacingCharacters(in: bs2!.replaceRange, with: bs2!.replacement),
            "\t- "
        )
        XCTAssertEqual(bs2?.newSelection, NSRange(location: 3, length: 0))
    }

    func testOrderedListReturnContinuesNumberingAndTabIndents() {
        let line = "\t1. First step"
        let ret = OutlineEditorEngine.outlineReturnEdit(in: line, selection: NSRange(location: (line as NSString).length, length: 0))
        XCTAssertEqual(ret?.replacement, "\n\t2. ")

        let cnLine = "\t3、第三步"
        let cnRet = OutlineEditorEngine.outlineReturnEdit(in: cnLine, selection: NSRange(location: (cnLine as NSString).length, length: 0))
        XCTAssertEqual(cnRet?.replacement, "\n\t4、")

        let emptyOrdered = "\t\t2. "
        let out = OutlineEditorEngine.outlineReturnEdit(in: emptyOrdered, selection: NSRange(location: (emptyOrdered as NSString).length, length: 0))
        XCTAssertEqual((emptyOrdered as NSString).replacingCharacters(in: out!.replaceRange, with: out!.replacement), "\t2. ")

        let tabEdit = OutlineEditorEngine.indentLinesEdit(in: line, selection: NSRange(location: (line as NSString).length, length: 0), outdent: false)
        XCTAssertEqual((line as NSString).replacingCharacters(in: tabEdit!.replaceRange, with: tabEdit!.replacement), "\t\t1. First step")
        XCTAssertTrue(OutlineEditorEngine.isUnorderedBulletLine(in: line, at: 3))
    }
}
