import Foundation
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// 安全读写绑定到 Ideas（pipeline）模块的 Markdown 文件。
/// 所有读写串行在 `FileActor` 内，避免连点或并发刷新产生竞态。
@MainActor
final class MarkdownPipelineStore: MarkdownPipelineBackend {
    private actor FileActor {
        private struct CacheEntry {
            var mtime: Date
            var size: UInt64
            var key: String
            var document: MarkdownPipelineDocument
        }

        private var cache: [String: CacheEntry] = [:]

        func load(
            filePath: String,
            config: MarkdownPipelineConfig
        ) -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
            let fm = FileManager.default
            guard fm.fileExists(atPath: filePath) else {
                cache.removeValue(forKey: filePath)
                return .success(MarkdownPipelineDocument(items: [], sectionHeadings: []))
            }
            let attrs = try? fm.attributesOfItem(atPath: filePath)
            let mtime = attrs?[.modificationDate] as? Date ?? .distantPast
            let size = (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
            let key = config.cacheKey
            if let entry = cache[filePath], entry.mtime == mtime, entry.size == size, entry.key == key {
                return .success(entry.document)
            }
            let text: String
            do {
                text = try String(contentsOfFile: filePath, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }
            let doc = TagPipelineParser.parseDocument(text: text, filePath: filePath, config: config)
            cache[filePath] = CacheEntry(mtime: mtime, size: size, key: key, document: doc)
            return .success(doc)
        }

        func append(
            filePath: String,
            title: String,
            stageIndex: Int,
            targetSection: String?,
            config: MarkdownPipelineConfig
        ) -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
            let url = URL(fileURLWithPath: filePath)
            let existing: String
            switch readOrPrepare(url: url, initialContent: config.initialFileContent) {
            case .failure(let err): return .failure(err)
            case .success(let text): existing = text
            }

            let result: Result<String, MarkdownPipelineError>
            switch config.mode {
            case .headings:
                result = MarkdownPipelineParser.appendItem(
                    to: existing,
                    title: title,
                    stageIndex: stageIndex,
                    stages: config.stages,
                    doneTitle: config.doneTitle
                )
            case .tags:
                result = TagPipelineParser.appendItem(
                    to: existing,
                    title: title,
                    targetSection: targetSection,
                    defaultCaptureTags: config.defaultCaptureTags,
                    stages: config.stages,
                    doneTitle: config.doneTitle,
                    options: config.tagOptions
                )
            case .checklist:
                result = ChecklistPipelineParser.appendItem(
                    to: existing,
                    title: title
                )
            }
            return result.flatMap { writeAndReparse($0, url: url, config: config) }
        }

        func appendOutline(
            filePath: String,
            rawText: String,
            stageIndex: Int,
            targetSection: String?,
            config: MarkdownPipelineConfig
        ) -> Result<(document: MarkdownPipelineDocument, addedCount: Int), MarkdownPipelineError> {
            let url = URL(fileURLWithPath: filePath)
            let existing: String
            switch readOrPrepare(url: url, initialContent: config.initialFileContent) {
            case .failure(let err): return .failure(err)
            case .success(let text): existing = text
            }

            let result: Result<(updated: String, addedCount: Int), MarkdownPipelineError>
            switch config.mode {
            case .headings:
                result = MarkdownPipelineParser.appendOutline(
                    to: existing,
                    rawText: rawText,
                    stageIndex: stageIndex,
                    stages: config.stages,
                    doneTitle: config.doneTitle
                )
            case .tags:
                result = TagPipelineParser.appendOutline(
                    to: existing,
                    rawText: rawText,
                    targetSection: targetSection,
                    defaultCaptureTags: config.defaultCaptureTags,
                    stages: config.stages,
                    doneTitle: config.doneTitle,
                    options: config.tagOptions
                )
            case .checklist:
                result = ChecklistPipelineParser.appendOutline(
                    to: existing,
                    rawText: rawText
                )
            }
            return result.flatMap { payload in
                writeAndReparse(payload.updated, url: url, config: config).map { doc in
                    (doc, payload.addedCount)
                }
            }
        }

        func appendChildLine(
            item: MarkdownPipelineItem,
            childText: String,
            config: MarkdownPipelineConfig
        ) -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
            let url = URL(fileURLWithPath: item.filePath)
            let text: String
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }
            return TagPipelineParser.appendChildLine(
                in: text,
                lineIndex: item.lineIndex,
                expectedRawLine: item.rawLine,
                childText: childText
            ).flatMap { writeAndReparse($0, url: url, config: config) }
        }

        func move(
            item: MarkdownPipelineItem,
            toStageIndex: Int?,
            toDone: Bool,
            config: MarkdownPipelineConfig
        ) -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
            let url = URL(fileURLWithPath: item.filePath)
            let text: String
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }
            let result: Result<String, MarkdownPipelineError>
            switch config.mode {
            case .headings:
                result = MarkdownPipelineParser.moveItem(
                    in: text,
                    lineIndex: item.lineIndex,
                    expectedRawLine: item.rawLine,
                    toStageIndex: toStageIndex,
                    toDone: toDone,
                    stages: config.stages,
                    doneTitle: config.doneTitle
                )
            case .tags:
                result = TagPipelineParser.moveItem(
                    in: text,
                    lineIndex: item.lineIndex,
                    expectedRawLine: item.rawLine,
                    toStageIndex: toStageIndex,
                    toDone: toDone,
                    stages: config.stages,
                    doneTitle: config.doneTitle,
                    options: config.tagOptions
                )
            case .checklist:
                result = ChecklistPipelineParser.toggleDone(
                    in: text,
                    lineIndex: item.lineIndex,
                    expectedRawLine: item.rawLine,
                    toDone: toDone
                )
            }
            return result.flatMap { writeAndReparse($0, url: url, config: config) }
        }

        func updateTitle(
            item: MarkdownPipelineItem,
            newTitle: String,
            config: MarkdownPipelineConfig
        ) -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
            let url = URL(fileURLWithPath: item.filePath)
            let text: String
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }
            return MarkdownPipelineParser.updateTitle(
                in: text,
                lineIndex: item.lineIndex,
                expectedRawLine: item.rawLine,
                newTitle: newTitle
            ).flatMap { writeAndReparse($0, url: url, config: config) }
        }

        func delete(
            item: MarkdownPipelineItem,
            config: MarkdownPipelineConfig
        ) -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
            let url = URL(fileURLWithPath: item.filePath)
            let text: String
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }
            return MarkdownPipelineParser.deleteItem(
                in: text,
                lineIndex: item.lineIndex,
                expectedRawLine: item.rawLine,
                stages: config.stages,
                doneTitle: config.doneTitle
            ).flatMap { writeAndReparse($0, url: url, config: config) }
        }

        func mutateChildLine(
            filePath: String,
            lineIndex: Int,
            expectedRawLine: String,
            mutation: OutlineBulletMutation,
            config: MarkdownPipelineConfig
        ) -> Result<MarkdownPipelineDocument, ObsidianWriteError> {
            let url = URL(fileURLWithPath: filePath)
            let text: String
            do {
                text = try String(contentsOf: url, encoding: .utf8)
            } catch {
                return .failure(.fileUnreadable(error.localizedDescription))
            }
            return OutlineBulletCodec.apply(
                mutation,
                in: text,
                lineIndex: lineIndex,
                expectedRawLine: expectedRawLine
            ).flatMap { res in
                writeAndReparse(res.updatedText, url: url, config: config)
                    .mapError { .writeFailed($0.localizedMessage) }
            }
        }

        private func readOrPrepare(url: URL, initialContent: String? = nil) -> Result<String, MarkdownPipelineError> {
            let fm = FileManager.default
            if fm.fileExists(atPath: url.path) {
                do {
                    return .success(try String(contentsOf: url, encoding: .utf8))
                } catch {
                    return .failure(.fileUnreadable(error.localizedDescription))
                }
            }
            do {
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            } catch {
                return .failure(.writeFailed(error.localizedDescription))
            }
            return .success(initialContent ?? "")
        }

        private func writeAndReparse(
            _ text: String,
            url: URL,
            config: MarkdownPipelineConfig
        ) -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                return .failure(.writeFailed(error.localizedDescription))
            }
            let doc = TagPipelineParser.parseDocument(text: text, filePath: url.path, config: config)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) {
                let mtime = attrs[.modificationDate] as? Date ?? .distantPast
                let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
                cache[url.path] = CacheEntry(mtime: mtime, size: size, key: config.cacheKey, document: doc)
            } else {
                cache.removeValue(forKey: url.path)
            }
            return .success(doc)
        }
    }

    private let fileActor = FileActor()

    func load(filePath: String, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
        await fileActor.load(filePath: filePath, config: config)
    }

    func append(filePath: String, title: String, stageIndex: Int, targetSection: String?, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
        await fileActor.append(filePath: filePath, title: title, stageIndex: stageIndex, targetSection: targetSection, config: config)
    }

    func appendOutline(filePath: String, rawText: String, stageIndex: Int, targetSection: String?, config: MarkdownPipelineConfig) async -> Result<(document: MarkdownPipelineDocument, addedCount: Int), MarkdownPipelineError> {
        await fileActor.appendOutline(filePath: filePath, rawText: rawText, stageIndex: stageIndex, targetSection: targetSection, config: config)
    }

    func appendChildLine(item: MarkdownPipelineItem, childText: String, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
        await fileActor.appendChildLine(item: item, childText: childText, config: config)
    }

    func move(item: MarkdownPipelineItem, toStageIndex: Int?, toDone: Bool, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
        await fileActor.move(item: item, toStageIndex: toStageIndex, toDone: toDone, config: config)
    }

    func updateTitle(item: MarkdownPipelineItem, newTitle: String, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
        await fileActor.updateTitle(item: item, newTitle: newTitle, config: config)
    }

    func delete(item: MarkdownPipelineItem, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, MarkdownPipelineError> {
        await fileActor.delete(item: item, config: config)
    }

    func mutateChildLine(filePath: String, lineIndex: Int, expectedRawLine: String, mutation: OutlineBulletMutation, config: MarkdownPipelineConfig) async -> Result<MarkdownPipelineDocument, ObsidianWriteError> {
        await fileActor.mutateChildLine(filePath: filePath, lineIndex: lineIndex, expectedRawLine: expectedRawLine, mutation: mutation, config: config)
    }
}
