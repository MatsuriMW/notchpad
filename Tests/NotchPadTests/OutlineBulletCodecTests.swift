import Foundation
import XCTest
@testable import NotchPadCore
@testable import NotchPad

final class OutlineBulletCodecTests: XCTestCase {
    private let sampleDay = Date(timeIntervalSince1970: 1_798_000_000)

    func testPlainBulletAndOrderedLineRecognizedWithoutStealingEnglishWords() {
        let plain = OutlineBulletCodec.parseBulletLine("\t- Check config and tests ^blk-1")
        XCTAssertNotNil(plain)
        XCTAssertEqual(plain?.indent, "\t")
        XCTAssertEqual(plain?.bulletToken, "- ")
        XCTAssertFalse(plain?.isTaskLine ?? true)
        XCTAssertNil(plain?.keyword)
        XCTAssertEqual(plain?.rawTitle, "Check config and tests")
        XCTAssertEqual(plain?.trailingMeta, " ^blk-1")

        let ordered = OutlineBulletCodec.parseBulletLine("  2. API design doc")
        XCTAssertNotNil(ordered)
        XCTAssertTrue(ordered?.isOrdered ?? false)
        XCTAssertEqual(ordered?.orderedMarker, "2.")
        XCTAssertFalse(ordered?.isTaskLine ?? true)
        XCTAssertEqual(ordered?.rawTitle, "API design doc")

        let kw = OutlineBulletCodec.parseBulletLine("\t\t- DOING [#A] Review PR <!-- note --> ^id-9")
        XCTAssertEqual(kw?.keyword, "DOING")
        XCTAssertEqual(kw?.priority, .a)
        XCTAssertTrue(kw?.isTaskLine ?? false)
        XCTAssertFalse(kw?.isDone ?? true)
        XCTAssertEqual(kw?.rawTitle, "Review PR")
        XCTAssertEqual(kw?.trailingMeta, " <!-- note --> ^id-9")
    }

    func testMutationsOnPlainBulletAndOrderedLinePreserveIndentAndMetadata() {
        let doc = """
        - TODO Parent task
        \t- Check config and tests ^c1
        \t\t1. API design doc
        \t- [ ] Checkbox child
        """

        // Plain bullet -> setPriority
        guard case .success(let p1) = OutlineBulletCodec.apply(
            .setPriority(.a), in: doc, lineIndex: 1, expectedRawLine: "\t- Check config and tests ^c1"
        ) else {
            return XCTFail("Expected setPriority on plain bullet to succeed")
        }
        XCTAssertEqual(p1.updatedLine, "\t- [#A] Check config and tests ^c1")

        // Clear priority on plain bullet
        guard case .success(let p2) = OutlineBulletCodec.apply(
            .setPriority(nil), in: p1.updatedText, lineIndex: 1, expectedRawLine: "\t- [#A] Check config and tests ^c1"
        ) else {
            return XCTFail("Expected clear priority on plain bullet to succeed")
        }
        XCTAssertEqual(p2.updatedLine, "\t- Check config and tests ^c1")

        // Plain bullet -> toggleDone promotes to checkbox
        guard case .success(let t1) = OutlineBulletCodec.apply(
            .toggleDone(toDone: true), in: p1.updatedText, lineIndex: 1, expectedRawLine: "\t- [#A] Check config and tests ^c1"
        ) else {
            return XCTFail("Expected toggleDone on plain bullet to succeed")
        }
        XCTAssertEqual(t1.updatedLine, "\t- [x] [#A] Check config and tests ^c1")

        // Toggle back off
        guard case .success(let t2) = OutlineBulletCodec.apply(
            .toggleDone(toDone: false), in: t1.updatedText, lineIndex: 1, expectedRawLine: "\t- [x] [#A] Check config and tests ^c1"
        ) else {
            return XCTFail("Expected toggleDone off on checkbox to succeed")
        }
        XCTAssertEqual(t2.updatedLine, "\t- [ ] [#A] Check config and tests ^c1")

        // Plain bullet -> setKeyword promotes cleanly
        guard case .success(let k1) = OutlineBulletCodec.apply(
            .setKeyword("DOING"), in: doc, lineIndex: 1, expectedRawLine: "\t- Check config and tests ^c1"
        ) else {
            return XCTFail("Expected setKeyword on plain bullet to succeed")
        }
        XCTAssertEqual(k1.updatedLine, "\t- DOING Check config and tests ^c1")

        // Ordered line -> setPriority and updateTitle preserve numbering & indent
        guard case .success(let ordP) = OutlineBulletCodec.apply(
            .setPriority(.b), in: doc, lineIndex: 2, expectedRawLine: "\t\t1. API design doc"
        ), case .success(let ordT) = OutlineBulletCodec.apply(
            .updateTitle("Updated API spec"), in: ordP.updatedText, lineIndex: 2, expectedRawLine: "\t\t1. [#B] API design doc"
        ) else {
            return XCTFail("Expected ordered line mutations to succeed")
        }
        XCTAssertEqual(ordT.updatedLine, "\t\t1. [#B] Updated API spec")
    }

    func testDeleteChildLineGuardsGrandchildren() {
        let doc = """
        - TODO Parent
        \t- Child with kids
        \t\t- Grandchild
        \t- Leaf child
        """
        guard case .failure(.hasChildren(1)) = OutlineBulletCodec.apply(
            .delete(includeChildren: false),
            in: doc,
            lineIndex: 1,
            expectedRawLine: "\t- Child with kids"
        ) else {
            return XCTFail("Expected .hasChildren(1) confirmation guard")
        }

        guard case .success(let deleted) = OutlineBulletCodec.apply(
            .delete(includeChildren: true),
            in: doc,
            lineIndex: 1,
            expectedRawLine: "\t- Child with kids"
        ) else {
            return XCTFail("Expected delete(includeChildren: true) to succeed")
        }
        XCTAssertEqual(deleted.deletedLineCount, 2)
        XCTAssertEqual(deleted.updatedText, "- TODO Parent\n\t- Leaf child")
    }

    func testOutlineTreeBuilderPopulatesMetadataAtAllDepths() {
        let rawChildren = [
            "\t- DOING [#A] First child [[Wiki|Alias]] ^c1",
            "\t\t- [x] Done grandchild",
            "\t\t2. Plain ordered grandchild",
            "\t- Plain leaf child",
        ]
        let roots = OutlineTreeBuilder.buildTree(from: rawChildren)
        XCTAssertEqual(roots.count, 2)
        XCTAssertEqual(roots[0].keyword, "DOING")
        XCTAssertEqual(roots[0].priority, .a)
        XCTAssertEqual(roots[0].rawLine, rawChildren[0])
        XCTAssertEqual(roots[0].cleanTitle, "First child Alias")
        XCTAssertEqual(roots[0].childLines.count, 2)
        XCTAssertEqual(roots[0].children.count, 2)

        XCTAssertTrue(roots[0].children[0].isCheckbox)
        XCTAssertTrue(roots[0].children[0].isDone)
        XCTAssertEqual(roots[0].children[1].orderedMarker, "2.")
        XCTAssertFalse(roots[0].children[1].isTaskLine)
        XCTAssertEqual(roots[1].lineOffset, 3)
    }

    func testObsidianTaskParserDeduplicatesNestedTasksUnderTaskParentOnly() {
        let doc = """
        - TODO Parent task
        \t- TODO Nested child task
        \t\t- [ ] Nested grandchild checkbox
        \t- Plain child
        - Plain note heading
        \t- TODO Task under non-task bullet
        - TODO Sibling task
        """
        let parsed = ObsidianTaskParser.parse(
            text: doc,
            filePath: "/vault/2026_12_30.md",
            day: sampleDay,
            dayKey: "2026-12-30"
        )
        XCTAssertEqual(parsed.map(\.title), [
            "Parent task",
            "Task under non-task bullet",
            "Sibling task",
        ])
        XCTAssertEqual(parsed[0].childLineCount, 3)
        XCTAssertEqual(parsed[0].childLines.first, "\t- TODO Nested child task")
    }

    @MainActor
    func testObsidianDiaryStoreMutatesNestedChildLineEndToEnd() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchpad-child-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let file = dir.appendingPathComponent("2026_12_30.md")
        let initial = "- TODO Parent\n\t- Check config\n\t\t- Leaf detail\n"
        try initial.write(to: file, atomically: true, encoding: .utf8)

        let parent = ObsidianTask(
            id: "\(file.path):0",
            filePath: file.path,
            fileName: "2026_12_30.md",
            day: sampleDay,
            dayKey: "2026-12-30",
            lineIndex: 0,
            keyword: "TODO",
            isCheckbox: false,
            isDone: false,
            title: "Parent",
            childLineCount: 2,
            childLines: ["\t- Check config", "\t\t- Leaf detail"],
            timePrefix: nil,
            rawLine: "- TODO Parent"
        )
        let roots = OutlineTreeBuilder.buildTree(from: parent.childLines)
        let childTask = roots[0].asChildObsidianTask(parent: parent)
        let store = ObsidianDiaryStore()
        let source = DiarySourceConfig.obsidian(ObsidianSpec(vault: dir.path, diaryFolder: "."))

        guard case .success(let prioUpdated) = await store.setPriority(task: childTask, priority: .a, source: source) else {
            return XCTFail("Expected child setPriority to succeed")
        }
        XCTAssertEqual(prioUpdated.rawLine, "\t- [#A] Check config")

        guard case .success(let titleUpdated) = await store.updateTitle(task: prioUpdated, newTitle: "Verify config", source: source) else {
            return XCTFail("Expected child updateTitle to succeed")
        }
        XCTAssertEqual(titleUpdated.rawLine, "\t- [#A] Verify config")

        let persisted = try String(contentsOf: file, encoding: .utf8)
        XCTAssertEqual(persisted, "- TODO Parent\n\t- [#A] Verify config\n\t\t- Leaf detail\n")
    }

    @MainActor
    func testDemoDiaryBackendChildPriorityAndTitleMutationAvoidsSiblingCollision() async {
        let backend = DemoDiaryBackend()
        let source = DiarySourceConfig.obsidian(ObsidianSpec(vault: "/demo", diaryFolder: "."))
        guard case .success(let loaded) = await backend.loadTasks(source: source, days: 3) else {
            return XCTFail("Expected demo loadTasks to succeed")
        }
        guard let parent = loaded.tasks.first(where: { $0.lineIndex == 70 }),
              let sibling = loaded.tasks.first(where: { $0.lineIndex == 80 })
        else {
            return XCTFail("Expected spaced-out parent (70) and sibling (80) demo tasks")
        }
        let childNode = OutlineTreeBuilder.buildTree(from: parent.childLines)[0]
        let childTask = childNode.asChildObsidianTask(parent: parent)

        guard case .success(let prioUpdated) = await backend.setPriority(task: childTask, priority: .a, source: source) else {
            return XCTFail("Expected demo child setPriority(.a) to succeed")
        }
        XCTAssertEqual(prioUpdated.priority, .a)
        XCTAssertTrue(prioUpdated.rawLine.contains("[#A]"))

        guard case .success(let titleUpdated) = await backend.updateTitle(task: prioUpdated, newTitle: "Updated child title", source: source) else {
            return XCTFail("Expected demo child updateTitle to succeed using updated rawLine")
        }
        XCTAssertEqual(titleUpdated.title, "Updated child title")
        XCTAssertTrue(titleUpdated.rawLine.contains("[#A] Updated child title"))

        guard case .success(let reloaded) = await backend.loadTasks(source: source, days: 3),
              let reloadedSibling = reloaded.tasks.first(where: { $0.id == sibling.id })
        else {
            return XCTFail("Expected sibling task to remain intact")
        }
        XCTAssertEqual(reloadedSibling.priority, sibling.priority)
        XCTAssertEqual(reloadedSibling.title, sibling.title)
    }

    func testOutlineChildWindowPolicyCapsToLatestFive() {
        let nodes = (1...8).map { i in
            OutlineBlockNode(id: "\(i - 1)", lineOffset: i - 1, depth: 0, text: "Item \(i)")
        }

        // <= 5 returns all with hiddenCount 0
        let short = OutlineChildWindowPolicy.visibleSlice(from: Array(nodes.prefix(5)), newestFirst: false)
        XCTAssertEqual(short.nodes.map(\.text), ["Item 1", "Item 2", "Item 3", "Item 4", "Item 5"])
        XCTAssertEqual(short.hiddenCount, 0)

        // Manual outlines (chronological): show latest 5 (suffix)
        let chrono = OutlineChildWindowPolicy.visibleSlice(from: nodes, newestFirst: false)
        XCTAssertEqual(chrono.nodes.map(\.text), ["Item 4", "Item 5", "Item 6", "Item 7", "Item 8"])
        XCTAssertEqual(chrono.hiddenCount, 3)

        // Agent Deck outlines (newestFirst): show latest 5 (prefix)
        let agent = OutlineChildWindowPolicy.visibleSlice(from: nodes, newestFirst: true)
        XCTAssertEqual(agent.nodes.map(\.text), ["Item 1", "Item 2", "Item 3", "Item 4", "Item 5"])
        XCTAssertEqual(agent.hiddenCount, 3)

        // showAll returns full list
        let all = OutlineChildWindowPolicy.visibleSlice(from: nodes, newestFirst: false, showAll: true)
        XCTAssertEqual(all.nodes.count, 8)
        XCTAssertEqual(all.hiddenCount, 0)
    }

    @MainActor
    func testObsidianDiaryStoreThreadsCustomKeywordsThroughMutations() async throws {
        let fm = FileManager.default
        let vault = fm.temporaryDirectory.appendingPathComponent("notchpad-custom-kw-\(UUID().uuidString)", isDirectory: true)
        let diaryDir = vault.appendingPathComponent("日记", isDirectory: true)
        try fm.createDirectory(at: diaryDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: vault) }

        let spec = ObsidianSpec(
            vault: vault.path,
            diaryFolder: "日记",
            dateFormat: "YYYY_MM_DD",
            days: 1,
            openKeywords: ["CUSTOMOPEN"],
            readLogseqTasksConfig: false
        )
        let source = DiarySourceConfig.obsidian(spec)
        let today = try XCTUnwrap(ObsidianTaskParser.diaryPaths(
            vaultPath: spec.resolvedVaultPath,
            diaryFolder: spec.resolvedDiaryFolder,
            dateFormat: spec.resolvedDateFormat,
            days: 1
        ).first)
        try "- CUSTOMOPEN [#B] Custom keyword task\n".write(toFile: today.path, atomically: true, encoding: .utf8)

        let store = ObsidianDiaryStore()
        let loadResult = await store.loadTasks(source: source, days: 1)
        guard case .success(let loaded) = loadResult, let task = loaded.tasks.first else {
            return XCTFail("Expected custom keyword task to load")
        }
        XCTAssertEqual(task.keyword, "CUSTOMOPEN")
        XCTAssertEqual(task.priority, .b)

        guard case .success(let prioTask) = await store.setPriority(task: task, priority: .a, source: source) else {
            return XCTFail("Expected setPriority on custom keyword to succeed")
        }
        XCTAssertEqual(prioTask.rawLine, "- CUSTOMOPEN [#A] Custom keyword task")

        guard case .success(let renamedTask) = await store.updateTitle(task: prioTask, newTitle: "Renamed task", source: source) else {
            return XCTFail("Expected updateTitle on custom keyword to succeed")
        }
        XCTAssertEqual(renamedTask.rawLine, "- CUSTOMOPEN [#A] Renamed task")

        guard case .success(let doneTask) = await store.toggleDone(task: renamedTask, restoreKeyword: "CUSTOMOPEN", source: source) else {
            return XCTFail("Expected toggleDone on custom keyword to succeed")
        }
        XCTAssertTrue(doneTask.isDone)
        XCTAssertEqual(doneTask.rawLine, "- DONE [#A] Renamed task")

        guard case .success(let restoredTask) = await store.toggleDone(task: doneTask, restoreKeyword: "CUSTOMOPEN", source: source) else {
            return XCTFail("Expected toggleDone restore on custom keyword to succeed")
        }
        XCTAssertFalse(restoredTask.isDone)
        XCTAssertEqual(restoredTask.rawLine, "- CUSTOMOPEN [#A] Renamed task")
    }
}
