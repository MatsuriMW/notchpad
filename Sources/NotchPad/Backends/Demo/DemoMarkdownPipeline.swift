import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

@MainActor
final class DemoMarkdownPipeline: MarkdownPipelineBackend {
    private var docs: [String: String] = [:]

    func load(filePath: String, stages: [MarkdownPipelineStage], doneTitle: String) async -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
        let text = docs[filePath] ?? seedDocument(stages: stages, doneTitle: doneTitle)
        docs[filePath] = text
        return .success(MarkdownPipelineParser.parse(text: text, filePath: filePath, stages: stages, doneTitle: doneTitle))
    }

    func append(filePath: String, title: String, stageIndex: Int, stages: [MarkdownPipelineStage], doneTitle: String) async -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
        let current = docs[filePath] ?? seedDocument(stages: stages, doneTitle: doneTitle)
        return MarkdownPipelineParser.appendItem(to: current, title: title, stageIndex: stageIndex, stages: stages, doneTitle: doneTitle).map { updated in
            docs[filePath] = updated
            return MarkdownPipelineParser.parse(text: updated, filePath: filePath, stages: stages, doneTitle: doneTitle)
        }
    }

    func appendOutline(filePath: String, rawText: String, stageIndex: Int, stages: [MarkdownPipelineStage], doneTitle: String) async -> Result<(items: [MarkdownPipelineItem], addedCount: Int), MarkdownPipelineError> {
        let current = docs[filePath] ?? seedDocument(stages: stages, doneTitle: doneTitle)
        return MarkdownPipelineParser.appendOutline(to: current, rawText: rawText, stageIndex: stageIndex, stages: stages, doneTitle: doneTitle).map { payload in
            docs[filePath] = payload.updated
            return (MarkdownPipelineParser.parse(text: payload.updated, filePath: filePath, stages: stages, doneTitle: doneTitle), payload.addedCount)
        }
    }

    func move(item: MarkdownPipelineItem, toStageIndex: Int?, toDone: Bool, stages: [MarkdownPipelineStage], doneTitle: String) async -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
        let current = docs[item.filePath] ?? seedDocument(stages: stages, doneTitle: doneTitle)
        return MarkdownPipelineParser.moveItem(
            in: current,
            lineIndex: item.lineIndex,
            expectedRawLine: item.rawLine,
            toStageIndex: toStageIndex,
            toDone: toDone,
            stages: stages,
            doneTitle: doneTitle
        ).map { updated in
            docs[item.filePath] = updated
            return MarkdownPipelineParser.parse(text: updated, filePath: item.filePath, stages: stages, doneTitle: doneTitle)
        }
    }

    func updateTitle(item: MarkdownPipelineItem, newTitle: String, stages: [MarkdownPipelineStage], doneTitle: String) async -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
        let current = docs[item.filePath] ?? seedDocument(stages: stages, doneTitle: doneTitle)
        return MarkdownPipelineParser.updateTitle(
            in: current,
            lineIndex: item.lineIndex,
            expectedRawLine: item.rawLine,
            newTitle: newTitle
        ).map { updated in
            docs[item.filePath] = updated
            return MarkdownPipelineParser.parse(text: updated, filePath: item.filePath, stages: stages, doneTitle: doneTitle)
        }
    }

    func delete(item: MarkdownPipelineItem, stages: [MarkdownPipelineStage], doneTitle: String) async -> Result<[MarkdownPipelineItem], MarkdownPipelineError> {
        let current = docs[item.filePath] ?? seedDocument(stages: stages, doneTitle: doneTitle)
        return MarkdownPipelineParser.deleteItem(
            in: current,
            lineIndex: item.lineIndex,
            expectedRawLine: item.rawLine,
            stages: stages,
            doneTitle: doneTitle
        ).map { updated in
            docs[item.filePath] = updated
            return MarkdownPipelineParser.parse(text: updated, filePath: item.filePath, stages: stages, doneTitle: doneTitle)
        }
    }

    private func seedDocument(stages: [MarkdownPipelineStage], doneTitle: String) -> String {
        let s0 = stages.first?.title ?? L.s("选题", "Ideas")
        let s1 = stages.dropFirst().first?.title ?? L.s("待拍", "Ready to Film")
        return """
        ## \(s0)
        - \(L.s("用 [[刘海记]] 管理日常选题，参考 docs/config.md", "Track daily ideas with [[NotchPad]], see docs/config.md"))
        \t- \(L.s("支持行内折叠与展开子项（详见 https://github.com/MatsuriMW/notchpad）", "Inline expand/collapse for child lines (https://github.com/MatsuriMW/notchpad)"))
        \t- \(L.s("按关键词一键分组（兼容 [[双链]]）", "Group items by keyword (supports [[WikiLink]])"))
        - \(L.s("只有[[工具契约]]边界足够清晰，才能稳定地把复杂工作流拆成可验证的闭环；否则每加一个新功能都会在边界、并发和降级路径上留下隐患，最后需要反复人工补洞。", "Only when [[Tool Contract]] boundaries are crisp can complex workflows turn into verifiable loops; otherwise every new feature leaks edge cases across concurrency, retries, and fallback paths until manual patching takes over."))
        - \(L.s("录制 macOS 全局快捷键工作流演示", "Record a global shortcut workflow demo"))

        ## \(s1)
        - \(L.s("剪辑 GitHub PR 巡检短视频", "Edit GitHub PR triage short video"))

        ## \(doneTitle)
        - \(L.s("发布 NotchPad 1.5 介绍", "Publish NotchPad 1.5 intro"))
        """
    }
}
