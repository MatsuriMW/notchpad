import XCTest
@testable import NotchPadCore
@testable import NotchPad

@MainActor
final class RecordingCueStateTests: XCTestCase {
    func testStartStepClampAndStopLifecycle() {
        let state = RecordingCueState()
        var events: [Bool] = []
        state.onCueStateChanged = { events.append($0) }

        let item = RecordingCueItem(
            id: "cue-1",
            title: "Talk Outline",
            bullets: ["Intro", "Demo", "Wrap-up"]
        )
        state.start(item)
        XCTAssertEqual(state.activeCue, item)
        XCTAssertEqual(state.stepIndex, 0)
        XCTAssertEqual(events, [true])

        state.stepPrevious()
        XCTAssertEqual(state.stepIndex, 0)

        state.stepNext()
        XCTAssertEqual(state.stepIndex, 1)
        state.jump(to: 99)
        XCTAssertEqual(state.stepIndex, 2)
        state.stepNext()
        XCTAssertEqual(state.stepIndex, 2)
        state.jump(to: -5)
        XCTAssertEqual(state.stepIndex, 0)

        state.stop()
        XCTAssertNil(state.activeCue)
        XCTAssertEqual(state.stepIndex, 0)
        XCTAssertEqual(events, [true, false])
    }

    func testEmptyBulletsFallBackToTitle() {
        let pipelineItem = MarkdownPipelineItem(
            id: "/tmp/p.md:1",
            filePath: "/tmp/p.md",
            lineIndex: 1,
            stageIndex: 0,
            isDone: false,
            title: "Solo Cue",
            rawTitle: "Solo Cue",
            childLines: [],
            rawLine: "- Solo Cue"
        )
        let cue = RecordingCueItem.from(pipelineItem)
        XCTAssertEqual(cue.bullets, ["Solo Cue"])
    }

    func testShieldCallbacksAndUpdateAfterAppend() {
        let state = RecordingCueState()
        var shieldEvents: [Bool] = []
        state.onShieldChanged = { shieldEvents.append($0) }

        state.toggleShield()
        XCTAssertTrue(state.shieldEnabled)
        state.setShield(true) // no-op when unchanged
        state.setShield(false)
        XCTAssertFalse(state.shieldEnabled)
        XCTAssertEqual(shieldEvents, [true, false])

        let original = MarkdownPipelineItem(
            id: "/tmp/p.md:1",
            filePath: "/tmp/p.md",
            lineIndex: 1,
            stageIndex: 0,
            isDone: false,
            title: "Demo",
            rawTitle: "Demo",
            childLines: ["\t- Beat 1", "\t- Beat 2"],
            rawLine: "- Demo",
            sectionTitle: "Workflow"
        )
        state.start(.from(original))
        state.stepNext()

        let updated = MarkdownPipelineItem(
            id: "/tmp/p.md:3",
            filePath: "/tmp/p.md",
            lineIndex: 3,
            stageIndex: 0,
            isDone: false,
            title: "Demo",
            rawTitle: "Demo",
            childLines: ["\t- Beat 1", "\t- Beat 2", "\t- Beat 3"],
            rawLine: "- Demo",
            sectionTitle: "Workflow"
        )
        state.updateAfterAppend(items: [updated])
        XCTAssertEqual(state.activeCue?.lineIndex, 3)
        XCTAssertEqual(state.activeCue?.bullets, ["Beat 1", "Beat 2", "Beat 3"])
        XCTAssertEqual(state.stepIndex, 1)
    }

    func testCueFromPipelineItemStripsInlineTagsOnlyInTagMode() throws {
        let tagged = MarkdownPipelineItem(
            id: "/tmp/p.md:1",
            filePath: "/tmp/p.md",
            lineIndex: 1,
            stageIndex: 1,
            isDone: false,
            title: "实测 Nora 对话 #自媒体视频 #主题/其他 #选题/已录",
            rawTitle: "实测 Nora 对话 #自媒体视频 #主题/其他 #选题/已录",
            childLines: [],
            rawLine: "- 实测 Nora 对话 #自媒体视频 #主题/其他 #选题/已录"
        )
        let tagCue = RecordingCueItem.from(tagged, stripTags: true)
        XCTAssertEqual(tagCue.title, "实测 Nora 对话")
        XCTAssertEqual(tagCue.bullets, ["实测 Nora 对话"])

        let state = RecordingCueState()
        let specData = Data(#"{"type":"pipeline","title":"Media","file":"/tmp/p.md","pipelineMode":"tags"}"#.utf8)
        let tagSpec = try JSONDecoder().decode(TabSpec.self, from: specData)
        state.start(tagCue, spec: tagSpec)
        let updatedTagged = MarkdownPipelineItem(
            id: "/tmp/p.md:2",
            filePath: "/tmp/p.md",
            lineIndex: 2,
            stageIndex: 1,
            isDone: false,
            title: "实测 Nora 对话 #自媒体视频 #主题/其他 #选题/已录",
            rawTitle: "实测 Nora 对话 #自媒体视频 #主题/其他 #选题/已录",
            childLines: [],
            rawLine: "- 实测 Nora 对话 #自媒体视频 #主题/其他 #选题/已录"
        )
        state.updateAfterAppend(items: [updatedTagged])
        XCTAssertEqual(state.activeCue?.title, "实测 Nora 对话")

        let heading = MarkdownPipelineItem(
            id: "/tmp/h.md:1",
            filePath: "/tmp/h.md",
            lineIndex: 1,
            stageIndex: 0,
            isDone: false,
            title: "Fix bug #42",
            rawTitle: "Fix bug #42",
            childLines: [],
            rawLine: "- Fix bug #42"
        )
        let headingCue = RecordingCueItem.from(heading)
        XCTAssertEqual(headingCue.title, "Fix bug #42")
        XCTAssertEqual(headingCue.bullets, ["Fix bug #42"])
    }
}
