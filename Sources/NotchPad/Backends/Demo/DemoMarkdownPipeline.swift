import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

@MainActor
final class DemoMarkdownPipeline: MarkdownPipelineBackend {
    private var docs: [String: String] = [:]

    func load(filePath: String, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
        let text = docs[filePath] ?? seedDocument(for: config)
        docs[filePath] = text
        return .success(TagPipelineParser.parseDocument(text: text, filePath: filePath, config: config))
    }

    func append(filePath: String, title: String, stageIndex: Int, targetSection: String?, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
        let current = docs[filePath] ?? seedDocument(for: config)
        let result: Result<String, MarkdownPipelineError>
        switch config.mode {
        case .headings:
            result = MarkdownPipelineParser.appendItem(to: current, title: title, stageIndex: stageIndex, stages: config.stages, doneTitle: config.doneTitle)
        case .tags:
            result = TagPipelineParser.appendItem(to: current, title: title, targetSection: targetSection, defaultCaptureTags: config.defaultCaptureTags, stages: config.stages, doneTitle: config.doneTitle, options: config.tagOptions)
        case .checklist:
            result = ChecklistPipelineParser.appendItem(to: current, title: title)
        }
        return result.map { updated in
            docs[filePath] = updated
            return TagPipelineParser.parseDocument(text: updated, filePath: filePath, config: config)
        }
    }

    func appendOutline(filePath: String, rawText: String, stageIndex: Int, targetSection: String?, config: MarkdownPipelineConfig) async -> Result<(document: MarkdownPipelineDocument, addedCount: Int), MarkdownPipelineError> {
        let current = docs[filePath] ?? seedDocument(for: config)
        let result: Result<(updated: String, addedCount: Int), MarkdownPipelineError>
        switch config.mode {
        case .headings:
            result = MarkdownPipelineParser.appendOutline(to: current, rawText: rawText, stageIndex: stageIndex, stages: config.stages, doneTitle: config.doneTitle)
        case .tags:
            result = TagPipelineParser.appendOutline(to: current, rawText: rawText, targetSection: targetSection, defaultCaptureTags: config.defaultCaptureTags, stages: config.stages, doneTitle: config.doneTitle, options: config.tagOptions)
        case .checklist:
            result = ChecklistPipelineParser.appendOutline(to: current, rawText: rawText)
        }
        return result.map { payload in
            docs[filePath] = payload.updated
            return (TagPipelineParser.parseDocument(text: payload.updated, filePath: filePath, config: config), payload.addedCount)
        }
    }

    func appendChildLine(item: MarkdownPipelineItem, childText: String, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
        let current = docs[item.filePath] ?? seedDocument(for: config)
        return TagPipelineParser.appendChildLine(
            in: current,
            lineIndex: item.lineIndex,
            expectedRawLine: item.rawLine,
            childText: childText
        ).map { updated in
            docs[item.filePath] = updated
            return TagPipelineParser.parseDocument(text: updated, filePath: item.filePath, config: config)
        }
    }

    func move(item: MarkdownPipelineItem, toStageIndex: Int?, toDone: Bool, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
        let current = docs[item.filePath] ?? seedDocument(for: config)
        let result: Result<String, MarkdownPipelineError>
        switch config.mode {
        case .headings:
            result = MarkdownPipelineParser.moveItem(in: current, lineIndex: item.lineIndex, expectedRawLine: item.rawLine, toStageIndex: toStageIndex, toDone: toDone, stages: config.stages, doneTitle: config.doneTitle)
        case .tags:
            result = TagPipelineParser.moveItem(in: current, lineIndex: item.lineIndex, expectedRawLine: item.rawLine, toStageIndex: toStageIndex, toDone: toDone, stages: config.stages, doneTitle: config.doneTitle, options: config.tagOptions)
        case .checklist:
            result = ChecklistPipelineParser.toggleDone(in: current, lineIndex: item.lineIndex, expectedRawLine: item.rawLine, toDone: toDone)
        }
        return result.map { updated in
            docs[item.filePath] = updated
            return TagPipelineParser.parseDocument(text: updated, filePath: item.filePath, config: config)
        }
    }

    func updateTitle(item: MarkdownPipelineItem, newTitle: String, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
        let current = docs[item.filePath] ?? seedDocument(for: config)
        return MarkdownPipelineParser.updateTitle(
            in: current,
            lineIndex: item.lineIndex,
            expectedRawLine: item.rawLine,
            newTitle: newTitle
        ).map { updated in
            docs[item.filePath] = updated
            return TagPipelineParser.parseDocument(text: updated, filePath: item.filePath, config: config)
        }
    }

    func delete(item: MarkdownPipelineItem, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
        let current = docs[item.filePath] ?? seedDocument(for: config)
        return MarkdownPipelineParser.deleteItem(
            in: current,
            lineIndex: item.lineIndex,
            expectedRawLine: item.rawLine,
            stages: config.stages,
            doneTitle: config.doneTitle
        ).map { updated in
            docs[item.filePath] = updated
            return TagPipelineParser.parseDocument(text: updated, filePath: item.filePath, config: config)
        }
    }

    func mutateChildLine(filePath: String, lineIndex: Int, expectedRawLine: String, mutation: OutlineBulletMutation, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, ObsidianWriteError> {
        let current = docs[filePath] ?? seedDocument(for: config)
        return OutlineBulletCodec.apply(
            mutation,
            in: current,
            lineIndex: lineIndex,
            expectedRawLine: expectedRawLine
        ).map { res in
            docs[filePath] = res.updatedText
            return TagPipelineParser.parseDocument(text: res.updatedText, filePath: filePath, config: config)
        }
    }

    private func seedDocument(for config: MarkdownPipelineConfig) -> String {
        switch config.mode {
        case .headings:
            return seedHeadingsDocument(stages: config.stages, doneTitle: config.doneTitle)
        case .tags:
            return seedTagsDocument(config: config)
        case .checklist:
            return seedChecklistDocument()
        }
    }

    private func seedHeadingsDocument(stages: [MarkdownPipelineStage], doneTitle: String) -> String {
        let s0 = stages.first?.title ?? L.s("想法", "Ideas")
        let s1 = stages.dropFirst().first?.title ?? L.s("待办", "In Progress")
        return """
        ## \(s0)
        - \(L.s("用 [[刘海记]] 管理日常灵感，参考 docs/config.md", "Track daily ideas with [[NotchPad]], see docs/config.md"))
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

    private func seedTagsDocument(config: MarkdownPipelineConfig) -> String {
        let prefix = config.tagOptions.normalizedPrefix
        let s1Tag = config.stages.dropFirst().first.map { "#\(prefix)/\($0.stageTagName)" } ?? "#\(prefix)/in-progress"
        let s2Tag = config.stages.dropFirst(2).first.map { "#\(prefix)/\($0.stageTagName)" } ?? "#\(prefix)/recorded"
        let doneTag = "#\(prefix)/\(config.doneTitle)"
        let excludedTag = config.tagOptions.excludedStageTags.first.map { "#\(prefix)/\($0)" } ?? "#\(prefix)/archived"

        return """
        ## \(L.s("工作流", "Workflow"))
        - \(L.s("演示快捷键与提词模式联动", "Demo hotkey and focus cue workflow")) #video
        \t- \(L.s("开场 15 秒展示悬停展开与收起", "Open with 15s hover expand/collapse demo"))
        \t- \(L.s("展示免打扰锁防穿帮效果", "Show recording shield preventing accidental popups"))
        \t- \(L.s("结尾汇总快捷键与自动化入口", "Wrap up with shortcuts and URL scheme triggers"))
        - ![[demo-shot.png|640]]
        - \(L.s("写一篇 Markdown 行内标签协议说明", "Write a guide to inline tag pipelines")) \(s1Tag) #article

        ## \(L.s("工程实践", "Engineering"))
        - \(L.s("对比多模块与单模块编译差异", "Compare SPM multi-module vs single-module builds")) \(s2Tag) #video
        - \(L.s("整理双语快照回归门禁方案", "Summarize bilingual snapshot regression gates")) \(doneTag) #article
        - \(L.s("已归档旧方案备忘", "Old archived draft note")) \(excludedTag) #article
        """
    }

    private func seedChecklistDocument() -> String {
        let period = PipelineMonthPeriod.current()
        return """
        ---
        journal: 每月
        journal-date: \(period.yyyy)-\(period.mm)-01
        ---
        - [ ] \(L.s("梳理本月 3 个核心交付里程碑", "Review 3 core milestones for this month"))
        \t- \(L.s("确认 PR 自动审查与双构建门禁", "Confirm PR review loop and dual-build gate"))
        \t- \(L.s("整理月度复盘与下月优先级", "Draft monthly retrospective and next priorities"))
        - [ ] \(L.s("预约体检并复查年度预算", "Schedule annual checkup and review budget"))
        - [ ] \(L.s("把 [[灵感收件箱]] 中高价值选题推进到录制队列", "Move top topics from [[Ideas]] into recording queue"))
        - [x] \(L.s("完成 NotchPad 1.18 发布的配置备份", "Back up NotchPad config before 1.18 upgrade"))
        - [x] \(L.s("清理旧的临时测试分支", "Prune stale temporary test branches"))
        """
    }
}
