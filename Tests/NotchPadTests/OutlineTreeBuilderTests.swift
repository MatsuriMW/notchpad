import XCTest
@testable import NotchPadCore

final class OutlineTreeBuilderTests: XCTestCase {
    func testBuildsRecursiveTreeWithMixedTabsAndSpaces() {
        let rawLines = [
            "\t- Level 1 A [[笔记]] ^blk-1",
            "\t\t- Level 2 A1 <!-- note -->",
            "\t\t\t- Level 3 A1a",
            "      - Level 2 A2 (6 spaces)",
            "\t- Level 1 B",
            "   ",
            "\t1. Numbered C",
            "\t  - Nested under C (2 spaces)",
        ]

        let roots = OutlineTreeBuilder.buildTree(from: rawLines)
        XCTAssertEqual(roots.count, 3)

        XCTAssertEqual(roots[0].id, "0")
        XCTAssertEqual(roots[0].depth, 0)
        XCTAssertEqual(roots[0].text, "Level 1 A [[笔记]]")
        XCTAssertTrue(roots[0].hasChildren)
        XCTAssertEqual(roots[0].descendantCount, 3)
        XCTAssertEqual(roots[0].children.count, 2)

        XCTAssertEqual(roots[0].children[0].id, "0.0")
        XCTAssertEqual(roots[0].children[0].depth, 1)
        XCTAssertEqual(roots[0].children[0].text, "Level 2 A1")
        XCTAssertEqual(roots[0].children[0].descendantCount, 1)
        XCTAssertEqual(roots[0].children[0].children[0].text, "Level 3 A1a")
        XCTAssertEqual(roots[0].children[0].children[0].depth, 2)

        XCTAssertEqual(roots[0].children[1].id, "0.1")
        XCTAssertEqual(roots[0].children[1].depth, 1)
        XCTAssertEqual(roots[0].children[1].text, "Level 2 A2 (6 spaces)")
        XCTAssertFalse(roots[0].children[1].hasChildren)

        XCTAssertEqual(roots[1].id, "1")
        XCTAssertEqual(roots[1].text, "Level 1 B")
        XCTAssertEqual(roots[1].descendantCount, 0)

        XCTAssertEqual(roots[2].id, "2")
        XCTAssertEqual(roots[2].orderedMarker, "1.")
        XCTAssertEqual(roots[2].text, "Numbered C")
        XCTAssertEqual(roots[2].descendantCount, 1)
        XCTAssertNil(roots[2].children[0].orderedMarker)
        XCTAssertEqual(roots[2].children[0].text, "Nested under C (2 spaces)")
    }

    func testEmptyAndMalformedIndentationGracefullyFlatten() {
        XCTAssertEqual(OutlineTreeBuilder.buildTree(from: []), [])
        XCTAssertEqual(OutlineTreeBuilder.buildTree(from: ["   ", "\t"]), [])

        let odd = [
            "        - Deep start",
            "  - Shallower sibling",
            "    - Child of shallower",
        ]
        let roots = OutlineTreeBuilder.buildTree(from: odd)
        XCTAssertEqual(roots.count, 2)
        XCTAssertEqual(roots[0].text, "Deep start")
        XCTAssertEqual(roots[1].text, "Shallower sibling")
        XCTAssertEqual(roots[1].children.map(\.text), ["Child of shallower"])
    }
}
