import XCTest
@testable import NotchPadCore

final class WikiLinkParserTests: XCTestCase {
    func testPlainTextAndEmptyString() {
        XCTAssertEqual(WikiLinkParser.parse(""), [])
        XCTAssertEqual(WikiLinkParser.parse("纯文本待办事项"), [.plain("纯文本待办事项")])
        XCTAssertEqual(WikiLinkParser.extractLinks(from: "纯文本待办事项"), [])
    }

    func testParsesNoteAliasHeadingAndBlockLinks() {
        let input = "参考 [[刘海记]]、[[outline sidebar|Outline Sidebar]]、[[软件设计#子层 DAG]]、[[软件设计#子层 DAG|DAG 规则]] 和 [[2026_12_22#^blk-1]]"
        let segments = WikiLinkParser.parse(input)

        XCTAssertEqual(segments.count, 10)
        XCTAssertEqual(segments[0], .plain("参考 "))
        XCTAssertEqual(segments[1], .wikiLink(WikiLink(target: "刘海记", raw: "[[刘海记]]")))
        XCTAssertEqual(segments[3], .wikiLink(WikiLink(target: "outline sidebar", alias: "Outline Sidebar", raw: "[[outline sidebar|Outline Sidebar]]")))
        XCTAssertEqual(segments[5], .wikiLink(WikiLink(target: "软件设计", heading: "子层 DAG", raw: "[[软件设计#子层 DAG]]")))
        XCTAssertEqual(segments[7], .wikiLink(WikiLink(target: "软件设计", heading: "子层 DAG", alias: "DAG 规则", raw: "[[软件设计#子层 DAG|DAG 规则]]")))
        XCTAssertEqual(segments[9], .wikiLink(WikiLink(target: "2026_12_22", heading: "^blk-1", raw: "[[2026_12_22#^blk-1]]")))

        if case .wikiLink(let l1) = segments[1] {
            XCTAssertEqual(l1.displayText, "刘海记")
            XCTAssertEqual(l1.obsidianTarget, "刘海记")
        } else { XCTFail("Expected wikiLink") }

        if case .wikiLink(let l2) = segments[3] {
            XCTAssertEqual(l2.displayText, "Outline Sidebar")
            XCTAssertEqual(l2.obsidianTarget, "outline sidebar")
        } else { XCTFail("Expected wikiLink") }

        if case .wikiLink(let l3) = segments[5] {
            XCTAssertEqual(l3.displayText, "软件设计 › 子层 DAG")
            XCTAssertEqual(l3.obsidianTarget, "软件设计")
        } else { XCTFail("Expected wikiLink") }

        if case .wikiLink(let l4) = segments[7] {
            XCTAssertEqual(l4.displayText, "DAG 规则")
            XCTAssertEqual(l4.obsidianTarget, "软件设计")
        } else { XCTFail("Expected wikiLink") }

        if case .wikiLink(let l5) = segments[9] {
            XCTAssertEqual(l5.displayText, "2026_12_22")
            XCTAssertEqual(l5.obsidianTarget, "2026_12_22")
        } else { XCTFail("Expected wikiLink") }
    }

    func testAdjacentLinksAndMalformedPatterns() {
        let adjacent = WikiLinkParser.parse("[[IP]][[自媒体]] 思考")
        XCTAssertEqual(adjacent, [
            .wikiLink(WikiLink(target: "IP", raw: "[[IP]]")),
            .wikiLink(WikiLink(target: "自媒体", raw: "[[自媒体]]")),
            .plain(" 思考"),
        ])

        let malformed = "未闭合 [[abc 和空 [[]] 以及换行 [[foo\nbar]] 和 [[baz\r\nqux]] 保留"
        XCTAssertEqual(WikiLinkParser.parse(malformed), [.plain(malformed)])
        XCTAssertEqual(WikiLinkParser.extractLinks(from: "[[crlf\r\nline]] [[cr\rline]]"), [])

        let nestedOpen = "前面 [[未完 [[正常链接]] 后面"
        XCTAssertEqual(WikiLinkParser.parse(nestedOpen), [
            .plain("前面 [[未完 "),
            .wikiLink(WikiLink(target: "正常链接", raw: "[[正常链接]]")),
            .plain(" 后面"),
        ])
    }

    func testExtractLinksDeduplicatesInAppearanceOrder() {
        let input = "[[A]] 和 [[B|b]] 再 [[A]] 和 [[B|b]] 和 [[C]] 和 [[B|other]]"
        let links = WikiLinkParser.extractLinks(from: input)
        XCTAssertEqual(links.map(\.raw), ["[[A]]", "[[B|b]]", "[[C]]", "[[B|other]]"])
    }
}
